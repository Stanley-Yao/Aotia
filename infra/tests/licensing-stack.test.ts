import { test } from 'node:test';
import assert from 'node:assert/strict';
import { App } from 'aws-cdk-lib';
import { Template } from 'aws-cdk-lib/assertions';
import { LicensingStack } from '../lib/licensing-stack';

const template = Template.fromStack(new LicensingStack(new App(), 'Licensing', { terminationProtection: true }));

test('permanent purchased licenses cannot disappear through stack deletion or automatic expiry', () => {
  const table = Object.values(template.findResources('AWS::DynamoDB::Table'))[0];
  assert.equal(table.DeletionPolicy, 'Retain');
  assert.equal(table.Properties.DeletionProtectionEnabled, true);
  assert.equal(table.Properties.BillingMode, 'PAY_PER_REQUEST');
  assert.equal(table.Properties.PointInTimeRecoverySpecification.PointInTimeRecoveryEnabled, true);
  assert.deepEqual(table.Properties.TimeToLiveSpecification, { AttributeName: 'expiresAt', Enabled: true });
});

test('licensing permissions are limited to its table, three sandbox parameters and verified sender', () => {
  const policies = Object.values(template.findResources('AWS::IAM::Policy'));
  const json = JSON.stringify(policies);
  assert.doesNotMatch(json, /secretsmanager:|ssm:\*|ses:\*|dynamodb:\*|dynamodb:Scan|dynamodb:DeleteItem/);
  assert.equal(policies.length, 2);
  const statements = policies.flatMap(policy => policy.Properties.PolicyDocument.Statement);
  const actions = statements.flatMap((s: { Action: string | string[] }) => Array.isArray(s.Action) ? s.Action : [s.Action]).sort();
  assert.deepEqual(actions, ['dynamodb:GetItem', 'dynamodb:PutItem', 'dynamodb:UpdateItem', 'dynamodb:Query', 'lambda:InvokeFunction', 'ses:SendEmail', 'ssm:GetParameters'].sort());
  for (const statement of statements) assert.notEqual(statement.Resource, '*');
  assert.match(json, /license-signing-seed/);
  assert.match(json, /ses:FromAddress/);
  const role = Object.values(template.findResources('AWS::IAM::Role'))[0];
  assert.equal(role.Properties.Policies, undefined);
  assert.deepEqual(role.Properties.ManagedPolicyArns, [{
    'Fn::Join': ['', ['arn:', { Ref: 'AWS::Partition' }, ':iam::aws:policy/service-role/AWSLambdaBasicExecutionRole']],
  }]);
  template.resourceCountIs('AWS::SecretsManager::Secret', 0);
  template.resourceCountIs('AWS::KMS::Key', 0);
  template.resourceCountIs('AWS::SES::EmailIdentity', 0);
});

test('activation and payment requests are not retained in access logs or traces', () => {
  const stage = Object.values(template.findResources('AWS::ApiGatewayV2::Stage'))[0];
  assert.equal(stage.Properties.AccessLogSettings, undefined);
  const fn = Object.values(template.findResources('AWS::Lambda::Function'))[0];
  assert.notEqual(fn.Properties.TracingConfig?.Mode, 'Active');
  assert.equal(fn.Properties.ReservedConcurrentExecutions, 3);
  const routes = Object.values(template.findResources('AWS::ApiGatewayV2::Route')).map(r => r.Properties.RouteKey).sort();
  assert.deepEqual(routes, ['POST /checkout', 'POST /licenses/activate', 'POST /licenses/recovery/complete', 'POST /licenses/recovery/request', 'POST /licenses/recovery/verify', 'POST /stripe/webhook']);
});
