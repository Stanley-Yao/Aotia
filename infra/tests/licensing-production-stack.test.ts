import { test } from 'node:test';
import assert from 'node:assert/strict';
import { App } from 'aws-cdk-lib';
import { Template } from 'aws-cdk-lib/assertions';
import { LicensingStack } from '../lib/licensing-stack';

// Paying customers must never share test orders, test credentials or localhost checkout access.
test('production uses isolated credentials/config and public origins while retaining license records', () => {
  const stack = new LicensingStack(new App(), 'Production', { paymentEnvironment: 'production', terminationProtection: true });
  const template = Template.fromStack(stack);
  const fn = Object.values(template.findResources('AWS::Lambda::Function'))[0];
  assert.equal(fn.Properties.Environment.Variables.PAYMENT_ENVIRONMENT, 'production');
  assert.equal(fn.Properties.Environment.Variables.SECRET_PREFIX, '/aotia/production');
  const config = JSON.parse(fn.Properties.Environment.Variables.LICENSE_CONFIG);
  assert.equal(config.environment, 'production');
  assert.equal(typeof config.checkoutEnabled, 'boolean'); // Opening checkout is an explicit deployment setting.
  const policies = JSON.stringify(template.findResources('AWS::IAM::Policy'));
  assert.match(policies, /aotia\/production\/stripe-api-key/);
  assert.doesNotMatch(policies, /aotia\/sandbox/);
  const api = Object.values(template.findResources('AWS::ApiGatewayV2::Api'))[0];
  assert.deepEqual(api.Properties.CorsConfiguration.AllowOrigins, ['https://aotia.app']);
  const table = Object.values(template.findResources('AWS::DynamoDB::Table'))[0];
  assert.equal(table.DeletionPolicy, 'Retain');
  assert.equal(table.Properties.DeletionProtectionEnabled, true);
  assert.equal(stack.terminationProtection, true);
});
