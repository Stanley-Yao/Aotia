import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { runInNewContext } from 'node:vm';
import { App } from 'aws-cdk-lib';
import { Match, Template } from 'aws-cdk-lib/assertions';
import { WebsiteStack } from '../lib/website-stack';

const template = Template.fromStack(new WebsiteStack(new App(), 'TestWebsite', { env: { account: '123456789012', region: 'us-west-2' } }));

test('browser checkout can reach only the production license service, without a broad API wildcard', () => {
  const policies = Object.values(template.findResources('AWS::CloudFront::ResponseHeadersPolicy'));
  const csp = policies[0].Properties.ResponseHeadersPolicyConfig.SecurityHeadersConfig.ContentSecurityPolicy.ContentSecurityPolicy;
  const connect = csp.split(';').find((part: string) => part.trim().startsWith('connect-src'));
  assert.ok(connect?.includes('https://jo5md32up2.execute-api.us-west-2.amazonaws.com'), 'The live purchase button must not be blocked by the deployed browser policy');
  assert.ok(!connect.includes('9qxx8r1nbi') && !connect.includes('https://*.execute-api'), 'A production buyer must not be routed to sandbox or arbitrary APIs');
});

test('website files cannot be exposed directly through a public S3 bucket', () => {
  template.hasResourceProperties('AWS::S3::Bucket', {
    PublicAccessBlockConfiguration: { BlockPublicAcls: true, BlockPublicPolicy: true, IgnorePublicAcls: true, RestrictPublicBuckets: true },
    BucketEncryption: Match.anyValue(),
  });
  template.hasResourceProperties('AWS::CloudFront::OriginAccessControl', { OriginAccessControlConfig: { SigningBehavior: 'always', SigningProtocol: 'sigv4', OriginAccessControlOriginType: 's3' } });
});

test('visitor requests are not retained as CDN or API access logs', () => {
  template.hasResourceProperties('AWS::CloudFront::Distribution', { DistributionConfig: { Logging: Match.absent() } });
  template.hasResourceProperties('AWS::ApiGatewayV2::Stage', { AccessLogSettings: Match.absent(), DefaultRouteSettings: { ThrottlingBurstLimit: 5, ThrottlingRateLimit: 2 } });
  template.hasResourceProperties('AWS::CloudFront::OriginRequestPolicy', { OriginRequestPolicyConfig: {
    HeadersConfig: { HeaderBehavior: 'whitelist', Headers: ['Content-Type'] },
    CookiesConfig: { CookieBehavior: 'none' }, QueryStringsConfig: { QueryStringBehavior: 'all' },
  } });
});

test('public ingestion has bounded concurrency and namespace-scoped metric permission', () => {
  template.hasResourceProperties('AWS::Lambda::Function', { Runtime: 'nodejs22.x', ReservedConcurrentExecutions: 3, Timeout: 5 });
  template.hasResourceProperties('AWS::IAM::Policy', { PolicyDocument: { Statement: Match.arrayWith([
    { Action: 'cloudwatch:PutMetricData', Effect: 'Allow', Resource: '*', Condition: { StringEquals: { 'cloudwatch:namespace': 'AITranslator/Website' } } },
  ]) } });
});

test('root and locale routing serve static pages without turning missing files into successful pages', () => {
  const code = readFileSync(join(__dirname, '../lambda/routes.js'), 'utf8');
  for (const uri of ['/en', '/en/', '/zh', '/zh/', '/en/help', '/en/help/', '/zh/help', '/zh/help/', '/en/privacy', '/en/privacy/', '/zh/privacy', '/zh/privacy/', '/en/purchase-success', '/en/purchase-success/', '/zh/purchase-success', '/zh/purchase-success/']) {
    const result = runInNewContext(`${code};handler({request:{uri:${JSON.stringify(uri)}}});`);
    assert.equal(result.uri, uri.replace(/\/$/, '') + '/index.html');
  }
  const root = runInNewContext(`${code};handler({request:{uri:'/'}});`);
  assert.equal(root.statusCode, 308); assert.equal(root.headers.location.value, '/en/');
  for (const uri of ['/missing', '/fr/help/', '/en/help/missing', '/en/helpful']) {
    assert.equal(runInNewContext(`${code};handler({request:{uri:${JSON.stringify(uri)}}});`).uri, uri, 'Only published exact locale pages may rewrite to static documents');
  }
  template.hasResourceProperties('AWS::CloudFront::Distribution', { DistributionConfig: { CustomErrorResponses: Match.arrayWith([{ ErrorCode: 403, ResponseCode: 404, ResponsePagePath: '/404.html', ErrorCachingMinTTL: 10 }]) } });
});

test('failed metric publishing and API-level throttles remain observable without request logs', () => {
  const dashboard = JSON.stringify(template.findResources('AWS::CloudWatch::Dashboard'));
  assert.ok(dashboard.includes('AWS/ApiGateway') && dashboard.includes('5xx') && dashboard.includes('4xx'), 'HTTP 503 and API 429 counts must be graphed; Lambda Errors alone cannot show them');
});

// A root DNS alias must never be published before CloudFront accepts that hostname over TLS.
test('binding aotia.app requires its certificate and keeps the existing distribution secure', () => {
  const certificateArn = 'arn:aws:acm:us-east-1:123456789012:certificate/12345678-1234-1234-1234-123456789012';
  const domain = Template.fromStack(new WebsiteStack(new App(), 'DomainWebsite', {
    env: { account: '123456789012', region: 'us-west-2' }, certificateArn,
  }));
  domain.hasResourceProperties('AWS::CloudFront::Distribution', { DistributionConfig: {
    Aliases: ['aotia.app'], ViewerCertificate: { AcmCertificateArn: certificateArn, MinimumProtocolVersion: 'TLSv1.2_2021', SslSupportMethod: 'sni-only' },
  } });
  domain.resourceCountIs('AWS::Route53::HostedZone', 0);
});

// Mutable feeds must not be served from a stale cache; immutable release archives can be cached.
test('signed update feeds bypass CDN caching while versioned archives stay cacheable', () => {
  const distributions = template.findResources('AWS::CloudFront::Distribution');
  const config = Object.values(distributions)[0].Properties.DistributionConfig;
  const feed = config.CacheBehaviors.find((behavior: any) => behavior.PathPattern === 'updates/appcast.xml');
  const archives = config.CacheBehaviors.find((behavior: any) => behavior.PathPattern === 'updates/*');
  assert.ok(feed && archives, 'Release checks require explicit feed and archive routing');
  assert.ok(config.CacheBehaviors.indexOf(feed) < config.CacheBehaviors.indexOf(archives), 'The exact mutable feed rule must win before the archive wildcard');
  assert.equal(feed.CachePolicyId, '4135ea2d-6df8-44a3-9df3-4b5a84be39ad');
  assert.equal(archives.CachePolicyId, '658327ea-f89d-4fab-a63d-7e88639e58f6');
  for (const behavior of [feed, archives]) {
    const origin = config.Origins.find((entry: any) => entry.Id === behavior.TargetOriginId);
    const websiteOrigin = config.Origins.find((entry: any) => entry.Id === config.DefaultCacheBehavior.TargetOriginId);
    assert.deepEqual(origin.DomainName, websiteOrigin.DomainName);
    assert.ok(origin.OriginAccessControlId, "Update files must use the private S3 origin");
    assert.equal(behavior.ViewerProtocolPolicy, 'https-only');
    assert.equal(behavior.FunctionAssociations, undefined, 'Update URLs must reach their exact object keys');
  }
  const code = readFileSync(join(__dirname, '../lambda/routes.js'), 'utf8');
  for (const uri of ['/updates/appcast.xml', '/updates/Aotia-0.2.1-6-macos-arm64.zip']) {
    assert.equal(runInNewContext(`${code};handler({request:{uri:${JSON.stringify(uri)}}});`).uri, uri);
  }
});
