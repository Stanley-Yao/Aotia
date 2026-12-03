import { test } from 'node:test';
import assert from 'node:assert/strict';
import { App } from 'aws-cdk-lib';
import { Template } from 'aws-cdk-lib/assertions';
import { CrashReportsStack } from '../lib/crash-reports-stack';

const template = Template.fromStack(new CrashReportsStack(new App(), 'CrashTest'));
test('anonymous reports have short retention and no request logs, traces, identity store or secrets', () => {
  const groups = Object.values(template.findResources('AWS::Logs::LogGroup'));
  assert.equal(groups.length, 1); assert.equal(groups[0].Properties.RetentionInDays, 30);
  const stage = Object.values(template.findResources('AWS::ApiGatewayV2::Stage'))[0];
  assert.equal(stage.Properties.AccessLogSettings, undefined);
  assert.deepEqual(stage.Properties.DefaultRouteSettings, { ThrottlingBurstLimit: 3, ThrottlingRateLimit: 1 });
  const fn = Object.values(template.findResources('AWS::Lambda::Function'))[0];
  assert.equal(fn.Properties.TracingConfig?.Mode, undefined);
  assert.equal(fn.Properties.ReservedConcurrentExecutions, 1); assert.equal(fn.Properties.Timeout, 3);
  for (const type of ['AWS::DynamoDB::Table', 'AWS::SecretsManager::Secret', 'AWS::S3::Bucket', 'AWS::Cognito::UserPool']) template.resourceCountIs(type, 0);
});
test('crash handler permissions cannot read licenses, secrets, queues or other services', () => {
  const policies = Object.values(template.findResources('AWS::IAM::Policy'));
  const statements = policies.flatMap(policy => policy.Properties.PolicyDocument.Statement);
  assert.ok(statements.length > 0);
  for (const statement of statements) {
    const actions = Array.isArray(statement.Action) ? statement.Action : [statement.Action];
    assert.ok(actions.every((action: string) => ['logs:CreateLogStream', 'logs:PutLogEvents'].includes(action)));
    assert.notEqual(statement.Resource, '*');
  }
  const role = Object.values(template.findResources('AWS::IAM::Role'))[0];
  assert.equal(role.Properties.ManagedPolicyArns, undefined);
});
test('crashes use a dedicated single route instead of sharing payment ingestion', () => {
  const routes = Object.values(template.findResources('AWS::ApiGatewayV2::Route'));
  assert.deepEqual(routes.map(route => route.Properties.RouteKey), ['POST /diagnostics/crash']);
});
