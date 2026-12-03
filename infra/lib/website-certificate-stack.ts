import { Stack, type StackProps, CfnOutput, RemovalPolicy, aws_certificatemanager as acm } from 'aws-cdk-lib';
import type { Construct } from 'constructs';

export class WebsiteCertificateStack extends Stack {
  constructor(scope: Construct, id: string, props: StackProps) {
    super(scope, id, props);
    if (this.region !== 'us-east-1') throw new Error('CloudFront certificates must be provisioned in us-east-1');
    const certificate = new acm.Certificate(this, 'WebsiteCertificate', {
      domainName: 'aotia.app',
      validation: acm.CertificateValidation.fromDns(),
    });
    certificate.applyRemovalPolicy(RemovalPolicy.RETAIN);
    new CfnOutput(this, 'CertificateArn', { value: certificate.certificateArn });
  }
}
