import Stripe from 'stripe';
import { DynamoDBClient } from '@aws-sdk/client-dynamodb';
import { DynamoDBDocumentClient } from '@aws-sdk/lib-dynamodb';
import { SSMClient, GetParametersCommand } from '@aws-sdk/client-ssm';
import { SESv2Client, SendEmailCommand } from '@aws-sdk/client-sesv2';
import { LambdaClient, InvokeCommand } from '@aws-sdk/client-lambda';
import { createRecoveryStore } from './recovery-store.mjs';
import { createRecoveryService } from './recovery.mjs';
import { renderRecoveryEmail } from './recovery-email.mjs';
import { createStore } from './store.mjs';
import { createLicenseService, RequestError } from './service.mjs';
import { renderLicenseEmail } from './email.mjs';

const region = process.env.AWS_REGION || 'us-west-2';
const ssm = new SSMClient({ region });
const ses = new SESv2Client({ region });
const lambdaClient = new LambdaClient({ region });
const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({ region }), { marshallOptions: { removeUndefinedValues: true } });
let cached;
let cachedAt = 0;
async function runtime() {
  if (cached && Date.now() - cachedAt < 300000) return cached;
  const prefix = process.env.SECRET_PREFIX;
  const environment = process.env.PAYMENT_ENVIRONMENT;
  const config = JSON.parse(process.env.LICENSE_CONFIG || '{}');
  if (!['sandbox', 'production'].includes(environment) || prefix !== `/aotia/${environment}` || config.environment !== environment) throw new RequestError(503, 'licensing_not_configured');
  const names = ['stripe-api-key', 'stripe-webhook-secret', 'license-signing-seed'].map(n => `${prefix}/${n}`);
  const result = await ssm.send(new GetParametersCommand({ Names: names, WithDecryption: true }));
  const values = new Map(result.Parameters?.map(p => [p.Name, p.Value]));
  if (names.some(n => !values.get(n))) throw new RequestError(503, 'licensing_not_configured');
  const key = values.get(names[0]);
  const keyMode = environment === 'sandbox' ? 'test' : 'live';
  if (!key.startsWith(`sk_${keyMode}_`) && !key.startsWith(`rk_${keyMode}_`)) throw new RequestError(503, 'wrong_payment_environment');
  const stripe = new Stripe(key, { maxNetworkRetries: 1, timeout: 7000 });
  cached = {
    stripe, webhookSecret: values.get(names[1]),
    recovery: createRecoveryService({ config, seed: values.get(names[2]),
      store: createRecoveryStore(ddb, process.env.LICENSE_TABLE),
      enqueue: async event => {
        const result = await lambdaClient.send(new InvokeCommand({ FunctionName: process.env.AWS_LAMBDA_FUNCTION_NAME,
          InvocationType: 'Event', Payload: Buffer.from(JSON.stringify(event)) }));
        if (result.StatusCode !== 202) throw new Error('recovery_enqueue_failed');
      },
      mailer: async ({ email, ...content }) => {
        const rendered = renderRecoveryEmail(content);
        await ses.send(new SendEmailCommand({ FromEmailAddress: process.env.LICENSE_FROM_EMAIL,
          Destination: { ToAddresses: [email] },
          Content: { Simple: { Subject: { Data: rendered.subject, Charset: 'UTF-8' }, Body: { Html: { Data: rendered.html, Charset: 'UTF-8' }, Text: { Data: rendered.text, Charset: 'UTF-8' } } } },
        }));
      },
    }),
    service: createLicenseService({ config, seed: values.get(names[2]), stripe,
      store: createStore(ddb, process.env.LICENSE_TABLE),
      mailer: async ({ email, ...content }) => {
        const rendered = renderLicenseEmail(content);
        await ses.send(new SendEmailCommand({ FromEmailAddress: process.env.LICENSE_FROM_EMAIL,
          Destination: { ToAddresses: [email] },
          Content: { Simple: { Subject: { Data: rendered.subject, Charset: 'UTF-8' }, Body: { Html: { Data: rendered.html, Charset: 'UTF-8' }, Text: { Data: rendered.text, Charset: 'UTF-8' } } } },
        }));
      },
    }),
  };
  cachedAt = Date.now();
  return cached;
}

export function createHandler(loadRuntime = runtime) {
  return async event => {
    // Only IAM-authorized direct invocations can enter the mail worker; HTTP bodies cannot.
    if (!event.requestContext && event.source === 'aotia.recovery-mail' &&
        Object.keys(event).every(key => ['source', 'recoveryId'].includes(key))) {
      const { recovery } = await loadRuntime();
      await recovery.deliverRecoveryMail(event);
      return;
    }
    const response = (statusCode, body) => ({ statusCode, headers: { 'content-type': 'application/json', 'cache-control': 'no-store' }, body: JSON.stringify(body) });
    try {
      if (event.requestContext?.http?.method !== 'POST') return response(405, { error: 'method_not_allowed' });
      if (event.rawQueryString) return response(400, { error: 'query_not_allowed' });
      const path = event.rawPath;
      if (!['/checkout', '/stripe/webhook', '/licenses/activate', '/licenses/recovery/request', '/licenses/recovery/verify', '/licenses/recovery/complete'].includes(path)) return response(404, { error: 'not_found' });
      const raw = Buffer.from(event.body || '', event.isBase64Encoded ? 'base64' : 'utf8');
      if (raw.length > 65536) return response(413, { error: 'request_too_large' });
      const { stripe, webhookSecret, service, recovery } = await loadRuntime();
      if (path === '/stripe/webhook') {
        const signature = Object.entries(event.headers || {}).find(([k]) => k.toLowerCase() === 'stripe-signature')?.[1];
        let verified;
        try { verified = stripe.webhooks.constructEvent(raw, signature, webhookSecret); }
        catch { return response(400, { error: 'invalid_signature' }); }
        await service.webhook(verified);
        return response(200, { received: true });
      }
      let body;
      try { body = JSON.parse(raw.toString('utf8')); } catch { return response(400, { error: 'invalid_json' }); }
      if (!body || typeof body !== 'object' || Array.isArray(body)) return response(400, { error: 'invalid_body' });
      if (path.startsWith('/licenses/recovery/')) return response(200, await recovery[path.split('/').at(-1)](body));
      return response(200, await (path === '/checkout' ? service.checkout(body) : service.activate(body)));
    } catch (error) {
      // Never return SDK errors, credentials, email addresses, or license data.
      return response(error instanceof RequestError ? error.status : 503, { error: error instanceof RequestError ? error.code : 'service_unavailable' });
    }
  };
}
export const handler = createHandler();
