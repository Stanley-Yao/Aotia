import { test } from 'node:test';
import assert from 'node:assert/strict';
import { App } from 'aws-cdk-lib';
import { Template } from 'aws-cdk-lib/assertions';
import { WebsiteCertificateStack } from '../lib/website-certificate-stack';

test('the CDN certificate uses DNS validation without moving authoritative DNS out of Cloudflare', () => {
  const template = Template.fromStack(new WebsiteCertificateStack(new App(), 'TestCertificate', { env: { account: '123456789012', region: 'us-east-1' } }));
  template.hasResourceProperties('AWS::CertificateManager::Certificate', { DomainName: 'aotia.app', ValidationMethod: 'DNS' });
  template.resourceCountIs('AWS::Route53::HostedZone', 0);
  assert.equal(Object.values(template.findResources('AWS::CertificateManager::Certificate'))[0].DeletionPolicy, 'Retain');
});
test('a certificate created outside the CloudFront region fails before deployment', () => {
  assert.throws(() => new WebsiteCertificateStack(new App(), 'WrongRegion', { env: { account: '123456789012', region: 'us-west-2' } }), /us-east-1/);
});
