import { join } from 'node:path';
import {
  Stack, type StackProps, Duration, RemovalPolicy, CfnOutput,
  aws_logs as logs, aws_lambda as lambda, aws_iam as iam,
  aws_apigatewayv2 as apigateway, aws_apigatewayv2_integrations as integrations,
} from 'aws-cdk-lib';
import type { Construct } from 'constructs';

export class CrashReportsStack extends Stack {
  constructor(scope: Construct, id: string, props?: StackProps) {
    super(scope, id, props);
    const reports = new logs.LogGroup(this, 'AnonymousCrashReports', {
      retention: logs.RetentionDays.ONE_MONTH,
      removalPolicy: RemovalPolicy.RETAIN,
    });
    const role = new iam.Role(this, 'CrashCollectorRole', {
      assumedBy: new iam.ServicePrincipal('lambda.amazonaws.com'),
    });
    role.addToPolicy(new iam.PolicyStatement({
      actions: ['logs:CreateLogStream', 'logs:PutLogEvents'], resources: [reports.logGroupArn],
    }));
    const collector = new lambda.Function(this, 'CrashCollector', {
      runtime: lambda.Runtime.NODEJS_22_X,
      architecture: lambda.Architecture.ARM_64,
      handler: 'index.handler',
      code: lambda.Code.fromAsset(join(__dirname, '../dist/crashes')),
      role, logGroup: reports,
      memorySize: 128, timeout: Duration.seconds(3), reservedConcurrentExecutions: 1,
      tracing: lambda.Tracing.DISABLED,
    });
    const api = new apigateway.HttpApi(this, 'CrashApi', {
      description: 'Optional anonymous Aotia crash diagnostics; strict field allowlist and no access logs',
    });
    api.addRoutes({
      path: '/diagnostics/crash', methods: [apigateway.HttpMethod.POST],
      integration: new integrations.HttpLambdaIntegration('CrashIntegration', collector),
    });
    const stage = api.defaultStage!.node.defaultChild as apigateway.CfnStage;
    stage.defaultRouteSettings = { throttlingRateLimit: 1, throttlingBurstLimit: 3 };
    new CfnOutput(this, 'CrashReportUrl', { value: `${api.apiEndpoint}/diagnostics/crash` });
    new CfnOutput(this, 'CrashReportLogGroup', { value: reports.logGroupName });
  }
}
