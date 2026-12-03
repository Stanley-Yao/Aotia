# Aotia infrastructure source

AWS CDK in TypeScript, Lambda on Node.js, DynamoDB on-demand licensing, SES email, SSM SecureString payment/signing credentials, CloudFront/S3 website hosting and optional anonymous aggregate metrics/crash diagnostics.

```sh
npm ci
npm run typecheck
npm test
```

`npm test` bundles all three Lambda assets before testing so a clean checkout does not depend on an earlier deployment build. Tests use synthetic Stripe payloads and in-memory doubles, not real purchases. Website tests also read source in `../website`.

## Deploying your own instance

No production deployment state or credentials are included. `cdk.json` has no account or certificate binding. The `config/licensing-*.json` files contain synthetic Price IDs; production checkout is disabled. Replace those values, use your own AWS account, domain, SES sender, Stripe products and tax settings, and review the CDK diff before deploying. Do not point forks at Aotia's production service or publish the unchanged Aotia-branded website as your own.

Stacks still contain Aotia domain/contact defaults as source examples. Configure them for your deployment. Supply your own SSM `/aotia/{sandbox,production}/{stripe-api-key,stripe-webhook-secret,license-signing-seed}` SecureString values outside CloudFormation. Never commit those values or rotate a signing seed without planning migration for existing offline licenses. Valid tax registrations and collection obligations must be established independently; `automaticTax: false` is an example setting, not a tax-exemption determination.

Run CDK from this directory only. Build the website and bundle the Lambda assets first, then synth/diff for your account and context before any deployment. This publication did not deploy or modify any AWS/Stripe resources. Owner-specific operational scripts and paid-order traces are intentionally excluded.
