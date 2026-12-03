import { App, Tags } from 'aws-cdk-lib';
import { WebsiteCertificateStack } from '../lib/website-certificate-stack';
import { WebsiteStack } from '../lib/website-stack';
import { PaymentSecretsStack } from '../lib/payment-secrets-stack';
import { LicensingStack } from '../lib/licensing-stack';
import { CrashReportsStack } from '../lib/crash-reports-stack';

const app = new App();
new WebsiteStack(app, 'AITranslatorWebsite', {
  env: { account: app.node.tryGetContext('account') ?? process.env.CDK_DEFAULT_ACCOUNT, region: app.node.tryGetContext('region') ?? process.env.CDK_DEFAULT_REGION ?? 'us-west-2' },
  description: 'AI Offline Translator static website and aggregate anonymous event counts',
  certificateArn: app.node.tryGetContext('websiteCertificateArn'),
});
Tags.of(app).add('Project', 'AI-Offline-Translator');
Tags.of(app).add('ManagedBy', 'CDK');
new PaymentSecretsStack(app, 'AotiaPaymentSecrets', {
  env: { account: app.node.tryGetContext('account') ?? process.env.CDK_DEFAULT_ACCOUNT, region: app.node.tryGetContext('region') ?? process.env.CDK_DEFAULT_REGION ?? 'us-west-2' },
  description: 'Aotia sandbox payment secrets; values entered privately outside CloudFormation',
  terminationProtection: true,
});
new LicensingStack(app, 'AotiaLicensingSandbox', {
  env: { account: app.node.tryGetContext('account') ?? process.env.CDK_DEFAULT_ACCOUNT, region: app.node.tryGetContext('region') ?? process.env.CDK_DEFAULT_REGION ?? 'us-west-2' },
  description: 'Aotia sandbox licensing infrastructure; payment and activation not enabled',
  terminationProtection: true,
});

new WebsiteCertificateStack(app, 'AotiaWebsiteCertificate', {
  env: { account: app.node.tryGetContext('account') ?? process.env.CDK_DEFAULT_ACCOUNT, region: 'us-east-1' },
  description: 'Aotia CloudFront public TLS certificate; DNS validation is managed in Cloudflare',
});

new CrashReportsStack(app, 'AotiaAnonymousCrashReports', {
  env: { account: app.node.tryGetContext('account') ?? process.env.CDK_DEFAULT_ACCOUNT, region: app.node.tryGetContext('region') ?? process.env.CDK_DEFAULT_REGION ?? 'us-west-2' },
  description: 'Aotia optional anonymous crash diagnostics; no user identifiers or raw crash reports',
});

new LicensingStack(app, 'AotiaLicensingProduction', {
  env: { account: app.node.tryGetContext('account') ?? process.env.CDK_DEFAULT_ACCOUNT, region: app.node.tryGetContext('region') ?? process.env.CDK_DEFAULT_REGION ?? 'us-west-2' },
  description: 'Aotia production licensing; isolated from sandbox; checkout gated until verified',
  paymentEnvironment: 'production',
  terminationProtection: true,
});
