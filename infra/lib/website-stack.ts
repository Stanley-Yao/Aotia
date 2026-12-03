import { join } from 'node:path';
import {
  Stack, type StackProps, Duration, RemovalPolicy, CfnOutput,
  aws_s3 as s3, aws_cloudfront as cloudfront, aws_cloudfront_origins as origins,
  aws_s3_deployment as deployment, aws_lambda as lambda, aws_logs as logs,
  aws_iam as iam, aws_apigatewayv2 as apigateway, aws_apigatewayv2_integrations as integrations,
  aws_cloudwatch as cloudwatch, aws_certificatemanager as acm,
} from 'aws-cdk-lib';
import type { Construct } from 'constructs';

interface WebsiteStackProps extends StackProps { certificateArn?: string }

export class WebsiteStack extends Stack {
  constructor(scope: Construct, id: string, props?: WebsiteStackProps) {
    super(scope, id, props);
    if (props?.certificateArn && !/^arn:aws:acm:us-east-1:\d{12}:certificate\/[a-zA-Z0-9-]+$/.test(props.certificateArn)) throw new Error('Invalid CloudFront certificate ARN');
    const website = new s3.Bucket(this, 'WebsiteFiles', {
      blockPublicAccess: s3.BlockPublicAccess.BLOCK_ALL,
      encryption: s3.BucketEncryption.S3_MANAGED,
      enforceSSL: true,
      removalPolicy: RemovalPolicy.RETAIN,
    });
    const collectorLogs = new logs.LogGroup(this, 'CollectorLogs', {
      retention: logs.RetentionDays.ONE_WEEK,
      removalPolicy: RemovalPolicy.RETAIN,
    });
    const collector = new lambda.Function(this, 'EventCollector', {
      runtime: lambda.Runtime.NODEJS_22_X,
      architecture: lambda.Architecture.ARM_64,
      handler: 'index.handler',
      code: lambda.Code.fromAsset(join(__dirname, '../dist/lambda')),
      memorySize: 128,
      timeout: Duration.seconds(5),
      reservedConcurrentExecutions: 3,
      logGroup: collectorLogs,
      tracing: lambda.Tracing.DISABLED,
    });
    collector.addToRolePolicy(new iam.PolicyStatement({
      actions: ['cloudwatch:PutMetricData'], resources: ['*'],
      conditions: { StringEquals: { 'cloudwatch:namespace': 'AITranslator/Website' } },
    }));
    const api = new apigateway.HttpApi(this, 'EventsApi', {
      description: 'Fixed anonymous counters; no access logs, cookies, or visitor identifiers',
    });
    api.addRoutes({
      path: '/_events', methods: [apigateway.HttpMethod.POST],
      integration: new integrations.HttpLambdaIntegration('CollectorIntegration', collector),
    });
    const stage = api.defaultStage!.node.defaultChild as apigateway.CfnStage;
    stage.defaultRouteSettings = { throttlingRateLimit: 2, throttlingBurstLimit: 5 };
    // HTTP API access logging is deliberately not enabled: no raw visitor requests.
    const routes = new cloudfront.Function(this, 'WebsiteRoutes', {
      runtime: cloudfront.FunctionRuntime.JS_2_0,
      code: cloudfront.FunctionCode.fromFile({ filePath: join(__dirname, '../lambda/routes.js') }),
    });
    const headers = new cloudfront.ResponseHeadersPolicy(this, 'WebsiteHeaders', {
      securityHeadersBehavior: {
        contentTypeOptions: { override: true },
        frameOptions: { frameOption: cloudfront.HeadersFrameOption.DENY, override: true },
        referrerPolicy: { referrerPolicy: cloudfront.HeadersReferrerPolicy.NO_REFERRER, override: true },
        strictTransportSecurity: { accessControlMaxAge: Duration.days(365), override: true },
        contentSecurityPolicy: { contentSecurityPolicy: "default-src 'self'; script-src 'self' 'unsafe-inline' https://www.googletagmanager.com; style-src 'self' 'unsafe-inline'; img-src 'self' data: https://www.googletagmanager.com https://*.google-analytics.com; connect-src 'self' https://jo5md32up2.execute-api.us-west-2.amazonaws.com https://www.googletagmanager.com https://*.google-analytics.com https://*.google.com; object-src 'none'; base-uri 'self'; frame-ancestors 'none'; form-action 'none'", override: true },
      },
    });
    const cache = new cloudfront.CachePolicy(this, 'WebsiteCache', {
      defaultTtl: Duration.minutes(5), maxTtl: Duration.days(1), minTtl: Duration.seconds(0),
      enableAcceptEncodingGzip: true, enableAcceptEncodingBrotli: true,
    });
    const collectorRequestPolicy = new cloudfront.OriginRequestPolicy(this, 'CollectorRequestPolicy', {
      headerBehavior: cloudfront.OriginRequestHeaderBehavior.allowList('Content-Type'),
      cookieBehavior: cloudfront.OriginRequestCookieBehavior.none(),
      queryStringBehavior: cloudfront.OriginRequestQueryStringBehavior.all(),
    });
    const distribution = new cloudfront.Distribution(this, 'WebsiteCdn', {
      comment: 'AI Offline Translator landing page',
      ...(props?.certificateArn ? {
        domainNames: ['aotia.app'],
        certificate: acm.Certificate.fromCertificateArn(this, 'DomainCertificate', props.certificateArn),
        minimumProtocolVersion: cloudfront.SecurityPolicyProtocol.TLS_V1_2_2021,
      } : {}),
      enableLogging: false,
      defaultBehavior: {
        origin: origins.S3BucketOrigin.withOriginAccessControl(website),
        viewerProtocolPolicy: cloudfront.ViewerProtocolPolicy.REDIRECT_TO_HTTPS,
        cachePolicy: cache,
        responseHeadersPolicy: headers,
        functionAssociations: [{ function: routes, eventType: cloudfront.FunctionEventType.VIEWER_REQUEST }],
      },
      additionalBehaviors: {
        'updates/appcast.xml': {
          origin: origins.S3BucketOrigin.withOriginAccessControl(website),
          viewerProtocolPolicy: cloudfront.ViewerProtocolPolicy.HTTPS_ONLY,
          cachePolicy: cloudfront.CachePolicy.CACHING_DISABLED,
          responseHeadersPolicy: headers,
        },
        'updates/*': {
          origin: origins.S3BucketOrigin.withOriginAccessControl(website),
          viewerProtocolPolicy: cloudfront.ViewerProtocolPolicy.HTTPS_ONLY,
          cachePolicy: cloudfront.CachePolicy.CACHING_OPTIMIZED,
          responseHeadersPolicy: headers,
        },
        '_next/static/*': {
          origin: origins.S3BucketOrigin.withOriginAccessControl(website),
          viewerProtocolPolicy: cloudfront.ViewerProtocolPolicy.REDIRECT_TO_HTTPS,
          cachePolicy: cloudfront.CachePolicy.CACHING_OPTIMIZED,
          responseHeadersPolicy: headers,
        },
        '_events': {
          origin: new origins.HttpOrigin(`${api.httpApiId}.execute-api.${this.region}.${this.urlSuffix}`),
          allowedMethods: cloudfront.AllowedMethods.ALLOW_ALL,
          viewerProtocolPolicy: cloudfront.ViewerProtocolPolicy.HTTPS_ONLY,
          cachePolicy: cloudfront.CachePolicy.CACHING_DISABLED,
          originRequestPolicy: collectorRequestPolicy,
          responseHeadersPolicy: headers,
        },
      },
      errorResponses: [{ httpStatus: 403, responseHttpStatus: 404, responsePagePath: '/404.html', ttl: Duration.seconds(10) }],
    });
    new deployment.BucketDeployment(this, 'PublishWebsite', {
      sources: [deployment.Source.asset(join(__dirname, '../../website/out'))],
      destinationBucket: website,
      distribution,
      distributionPaths: ['/*'],
      prune: false,
      retainOnDelete: true,
    });
    const dashboard = new cloudwatch.Dashboard(this, 'WebsiteStatistics');
    const events = ['page_view', 'download_click', 'checkout_click'];
    for (const event of events) {
      dashboard.addWidgets(new cloudwatch.GraphWidget({
        title: `${event} — counts, not unique visitors`, width: 8,
        left: ['en', 'zh'].map(locale => new cloudwatch.Metric({
          namespace: 'AITranslator/Website', metricName: 'EventCount',
          dimensionsMap: { Event: event, Locale: locale }, statistic: 'Sum', period: Duration.hours(1),
          label: locale,
        })),
      }));
    }
    dashboard.addWidgets(new cloudwatch.GraphWidget({
      title: 'CloudFront requests (includes assets)', width: 12,
      left: [new cloudwatch.Metric({ namespace: 'AWS/CloudFront', metricName: 'Requests',
        dimensionsMap: { DistributionId: distribution.distributionId, Region: 'Global' },
        region: 'us-east-1', statistic: 'Sum', period: Duration.hours(1) })],
    }), new cloudwatch.GraphWidget({ title: 'Collector and API failures (including lost counts)', width: 12,
      left: [api.metricServerError({ statistic: 'Sum' }), api.metricClientError({ statistic: 'Sum' }), collector.metricErrors(), collector.metricThrottles()] }));
    new CfnOutput(this, 'WebsiteUrl', { value: `https://${distribution.distributionDomainName}` });
    new CfnOutput(this, 'DistributionId', { value: distribution.distributionId });
    new CfnOutput(this, 'StatisticsDashboard', { value: `https://${this.region}.console.aws.amazon.com/cloudwatch/home?region=${this.region}#dashboards/dashboard/${dashboard.dashboardName}` });
    new CfnOutput(this, 'WebsiteBucket', { value: website.bucketName });
  }
}
