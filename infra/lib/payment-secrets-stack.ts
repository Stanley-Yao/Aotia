import { Stack, type StackProps, RemovalPolicy, CfnOutput, aws_secretsmanager as secretsmanager } from 'aws-cdk-lib';
import type { Construct } from 'constructs';

export class PaymentSecretsStack extends Stack {
  constructor(scope: Construct, id: string, props?: StackProps) {
    super(scope, id, props);
    // The owner enters the Stripe key in Secrets Manager, outside CloudFormation.
    const key = new secretsmanager.CfnSecret(this, 'StripeSandboxKey', {
      name: 'aotia/sandbox/stripe-api-key',
      description: 'Restricted test API key for Aotia sandbox. Store the key as plain text; never use a live key here.',
      tags: [{ key: 'Environment', value: 'sandbox' }],
    });
    key.applyRemovalPolicy(RemovalPolicy.RETAIN);
    new CfnOutput(this, 'StripeSandboxKeyArn', { value: key.ref });
  }
}
