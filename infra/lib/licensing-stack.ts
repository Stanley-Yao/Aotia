import { join } from 'node:path';
import { readFileSync } from 'node:fs';
import {
  Stack, type StackProps, RemovalPolicy, Duration, CfnOutput,
  aws_dynamodb as dynamodb, aws_lambda as lambda, aws_logs as logs,
  aws_apigatewayv2 as apigateway, aws_apigatewayv2_integrations as integrations,
  aws_ses as ses,
  aws_iam as iam,
} from 'aws-cdk-lib';
import type { Construct } from 'constructs';

interface LicensingStackProps extends StackProps { paymentEnvironment?: 'sandbox' | 'production' }

export class LicensingStack extends Stack {
  constructor(scope: Construct, id: string, props?: LicensingStackProps) {
    super(scope, id, props);
    const environment = props?.paymentEnvironment ?? 'sandbox';
    const prefix = `/aotia/${environment}`;
    const records = new dynamodb.Table(this, 'LicenseRecords', {
      partitionKey: { name: 'pk', type: dynamodb.AttributeType.STRING },
      sortKey: { name: 'sk', type: dynamodb.AttributeType.STRING },
      billingMode: dynamodb.BillingMode.PAY_PER_REQUEST,
      encryption: dynamodb.TableEncryption.AWS_MANAGED,
      pointInTimeRecoverySpecification: { pointInTimeRecoveryEnabled: true },
      deletionProtection: true,
      timeToLiveAttribute: 'expiresAt',
      removalPolicy: RemovalPolicy.RETAIN,
    });
    const sender = ses.EmailIdentity.fromEmailIdentityName(this, 'ExistingLicenseSender', 'info@nvapp.ai');
    const logGroup = new logs.LogGroup(this, 'LicenseApiLogs', {
      retention: logs.RetentionDays.ONE_WEEK,
      removalPolicy: RemovalPolicy.RETAIN,
    });
    const handler = new lambda.Function(this, 'LicenseApiHandler', {
      runtime: lambda.Runtime.NODEJS_22_X,
      architecture: lambda.Architecture.ARM_64,
      handler: 'index.handler',
      code: lambda.Code.fromAsset(join(__dirname, '../dist/licensing')),
      timeout: Duration.seconds(30),
      memorySize: 256,
      reservedConcurrentExecutions: 3,
      logGroup,
      tracing: lambda.Tracing.DISABLED,
      environment: {
        LICENSE_TABLE: records.tableName, LICENSE_FROM_EMAIL: 'info@nvapp.ai', PAYMENT_ENVIRONMENT: environment,
        SECRET_PREFIX: prefix,
        LICENSE_CONFIG: readFileSync(join(__dirname, `../config/licensing-${environment}.json`), 'utf8'),
      },
    });
    handler.addToRolePolicy(new iam.PolicyStatement({
      actions: ['dynamodb:GetItem', 'dynamodb:PutItem', 'dynamodb:UpdateItem', 'dynamodb:Query'], resources: [records.tableArn],
    }));
    handler.addToRolePolicy(new iam.PolicyStatement({
      actions: ['ssm:GetParameters'],
      resources: ['stripe-api-key', 'stripe-webhook-secret', 'license-signing-seed'].map(name => this.formatArn({ service: 'ssm', resource: 'parameter', resourceName: `aotia/${environment}/${name}` })),
    }));
    handler.addToRolePolicy(new iam.PolicyStatement({
      actions: ['ses:SendEmail'], resources: [sender.emailIdentityArn],
      conditions: { StringEquals: { 'ses:FromAddress': 'info@nvapp.ai' } },
    }));
    new iam.Policy(this, 'RecoveryMailInvokePolicy', {
      roles: [handler.role!],
      statements: [new iam.PolicyStatement({ actions: ['lambda:InvokeFunction'], resources: [handler.functionArn] })],
    });
    handler.configureAsyncInvoke({ maxEventAge: Duration.minutes(10), retryAttempts: 2 });
    const api = new apigateway.HttpApi(this, 'LicenseApi', {
      description: `Aotia ${environment} hosted checkout, verified payment fulfillment and one-Mac activation`,
      corsPreflight: { allowOrigins: environment === 'production' ? ['https://aotia.app'] : ['https://aotia.app', 'https://d2chdj1tq14hc0.cloudfront.net', 'http://localhost:3000'], allowMethods: [apigateway.CorsHttpMethod.POST], allowHeaders: ['Content-Type'], maxAge: Duration.hours(1) },
    });
    api.addRoutes({
      path: '/checkout', methods: [apigateway.HttpMethod.POST],
      integration: new integrations.HttpLambdaIntegration('CheckoutIntegration', handler),
    });
    api.addRoutes({
      path: '/stripe/webhook', methods: [apigateway.HttpMethod.POST],
      integration: new integrations.HttpLambdaIntegration('WebhookIntegration', handler),
    });
    api.addRoutes({
      path: '/licenses/activate', methods: [apigateway.HttpMethod.POST],
      integration: new integrations.HttpLambdaIntegration('ActivationIntegration', handler),
    });
    for (const action of ['request', 'verify', 'complete']) {
      api.addRoutes({
        path: `/licenses/recovery/${action}`, methods: [apigateway.HttpMethod.POST],
        integration: new integrations.HttpLambdaIntegration(`Recovery${action}Integration`, handler),
      });
    }
    const stage = api.defaultStage!.node.defaultChild as apigateway.CfnStage;
    stage.defaultRouteSettings = { throttlingRateLimit: 2, throttlingBurstLimit: 5 };
    new CfnOutput(this, 'LicenseApiUrl', { value: api.apiEndpoint });
    new CfnOutput(this, 'LicenseTableName', { value: records.tableName });
    new CfnOutput(this, 'LicenseSenderArn', { value: sender.emailIdentityArn });
    new CfnOutput(this, 'PaymentEnvironment', { value: environment });
  }
}
