import { test } from 'node:test';
import assert from 'node:assert/strict';
import { App } from 'aws-cdk-lib';
import { Template } from 'aws-cdk-lib/assertions';
import { PaymentSecretsStack } from '../lib/payment-secrets-stack';

test('payment secret values remain outside deployment templates and survive stack removal', () => {
  const stack = new PaymentSecretsStack(new App(), 'Secrets', { terminationProtection: true });
  const template = Template.fromStack(stack);
  template.resourceCountIs('AWS::SecretsManager::Secret', 1);
  const secret = Object.values(template.findResources('AWS::SecretsManager::Secret'))[0];
  assert.equal(secret.Properties.Name, 'aotia/sandbox/stripe-api-key');
  assert.equal(secret.Properties.SecretString, undefined);
  assert.equal(secret.Properties.GenerateSecretString, undefined);
  assert.equal(secret.DeletionPolicy, 'Retain');
  assert.equal(secret.UpdateReplacePolicy, 'Retain');
  assert.equal(stack.terminationProtection, true);
  template.resourceCountIs('AWS::IAM::Policy', 0);
  template.resourceCountIs('AWS::SecretsManager::ResourcePolicy', 0);
});
