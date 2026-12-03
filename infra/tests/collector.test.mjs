import assert from "node:assert/strict";
import test from "node:test";

import { createHandler } from "../lambda/collector.mjs";

function request(overrides = {}) {
  return {
    version: "2.0",
    requestContext: { http: { method: "POST" } },
    headers: { "content-type": "application/json" },
    rawQueryString: "",
    body: JSON.stringify({ event: "page_view", locale: "en" }),
    isBase64Encoded: false,
    ...overrides,
  };
}

test("an allowed event publishes exactly one bounded count metric", async () => {
  const published = [];
  const handler = createHandler(async (input) => published.push(input));

  const response = await handler({
    version: "2.0",
    requestContext: { http: { method: "POST" } },
    headers: { "content-type": "application/json" },
    rawQueryString: "",
    body: JSON.stringify({ event: "download_click", locale: "zh" }),
    isBase64Encoded: false,
  });

  assert.deepEqual(response, { statusCode: 204 });
  assert.deepEqual(published, [
    {
      Namespace: "AITranslator/Website",
      MetricData: [
        {
          MetricName: "EventCount",
          Value: 1,
          Unit: "Count",
          Dimensions: [
            { Name: "Event", Value: "download_click" },
            { Name: "Locale", Value: "zh" },
          ],
        },
      ],
    },
  ]);
});

test("all and only allowlisted event and locale combinations publish bounded dimensions", async () => {
  const published = [];
  const handler = createHandler(async (input) => published.push(input));

  for (const event of ["page_view", "download_click", "checkout_click"]) {
    for (const locale of ["en", "zh"]) {
      const response = await handler(request({ body: JSON.stringify({ event, locale }) }));
      assert.deepEqual(response, { statusCode: 204 });
    }
  }

  assert.deepEqual(
    published.map(({ MetricData }) => MetricData[0].Dimensions),
    [
      [{ Name: "Event", Value: "page_view" }, { Name: "Locale", Value: "en" }],
      [{ Name: "Event", Value: "page_view" }, { Name: "Locale", Value: "zh" }],
      [{ Name: "Event", Value: "download_click" }, { Name: "Locale", Value: "en" }],
      [{ Name: "Event", Value: "download_click" }, { Name: "Locale", Value: "zh" }],
      [{ Name: "Event", Value: "checkout_click" }, { Name: "Locale", Value: "en" }],
      [{ Name: "Event", Value: "checkout_click" }, { Name: "Locale", Value: "zh" }],
    ],
  );
});

test("unknown or injected dimension values never reach the publisher", async () => {
  const published = [];
  const handler = createHandler(async (input) => published.push(input));
  const invalidPayloads = [
    { event: "signup", locale: "en" },
    { event: "page_view\nLocale=secret", locale: "en" },
    { event: { value: "page_view" }, locale: "en" },
    { event: "page_view", locale: "fr" },
    { event: "page_view", locale: "en/../../secret" },
    { event: "page_view", locale: null },
  ];

  for (const payload of invalidPayloads) {
    const response = await handler(request({ body: JSON.stringify(payload) }));
    assert.deepEqual(response, { statusCode: 400 });
  }
  assert.deepEqual(published, []);
});

test("extra fields and non-object JSON cannot persist URLs, identifiers, or user text", async () => {
  const published = [];
  const handler = createHandler(async (input) => published.push(input));
  const invalidBodies = [
    JSON.stringify({ event: "page_view", locale: "en", url: "https://private.example/path" }),
    JSON.stringify({ event: "page_view", locale: "en", userId: "customer-123" }),
    JSON.stringify({ event: "page_view", locale: "en", text: "private input" }),
    JSON.stringify(["page_view", "en"]),
    "null",
    '"page_view"',
  ];

  for (const body of invalidBodies) {
    const response = await handler(request({ body }));
    assert.deepEqual(response, { statusCode: 400 });
  }
  assert.deepEqual(published, []);
});

test("malformed requests are rejected without publishing", async () => {
  const cases = [
    [request({ body: "{" }), 400],
    [request({ body: undefined }), 400],
    [request({ body: { event: "page_view", locale: "en" } }), 400],
    [request({ headers: {} }), 415],
    [request({ headers: { "content-type": "text/plain" } }), 415],
    [request({ headers: { "content-type": "application/json-patch+json" } }), 415],
    [request({ requestContext: { http: { method: "GET" } } }), 405],
    [request({ requestContext: { http: {} } }), 405],
    [request({ version: "1.0" }), 400],
  ];

  for (const [event, statusCode] of cases) {
    let publishCount = 0;
    const handler = createHandler(async () => { publishCount += 1; });
    assert.deepEqual(await handler(event), { statusCode });
    assert.equal(publishCount, 0);
  }
});

test("a nonempty query string is rejected rather than accepted as telemetry", async () => {
  let publishCount = 0;
  const handler = createHandler(async () => { publishCount += 1; });

  assert.deepEqual(
    await handler(request({ rawQueryString: "url=https%3A%2F%2Fprivate.example" })),
    { statusCode: 400 },
  );
  assert.deepEqual(
    await handler(request({ rawQueryString: { url: "https://private.example" } })),
    { statusCode: 400 },
  );
  assert.deepEqual(
    await handler(request({ rawQueryString: undefined })),
    { statusCode: 400 },
  );
  assert.equal(publishCount, 0);
});

test("the 256-byte limit measures the decoded UTF-8 request body", async () => {
  let publishCount = 0;
  const handler = createHandler(async () => { publishCount += 1; });
  const exactLimitBody = "é".repeat(128);
  const encodedOversizeBody = Buffer.from("é".repeat(129), "utf8").toString("base64");

  assert.deepEqual(await handler(request({ body: exactLimitBody })), { statusCode: 400 });
  assert.deepEqual(await handler(request({ body: "é".repeat(129) })), { statusCode: 413 });
  assert.deepEqual(
    await handler(request({ body: encodedOversizeBody, isBase64Encoded: true })),
    { statusCode: 413 },
  );
  assert.equal(publishCount, 0);
});

test("valid base64 JSON is decoded, while invalid base64 and invalid UTF-8 are rejected", async () => {
  const published = [];
  const handler = createHandler(async (input) => published.push(input));
  const body = Buffer.from(JSON.stringify({ event: "checkout_click", locale: "en" }), "utf8")
    .toString("base64");

  assert.deepEqual(
    await handler(request({ body, isBase64Encoded: true })),
    { statusCode: 204 },
  );
  assert.deepEqual(
    await handler(request({ body: "not*base64", isBase64Encoded: true })),
    { statusCode: 400 },
  );
  assert.deepEqual(
    await handler(request({ body: "/w==", isBase64Encoded: true })),
    { statusCode: 400 },
  );
  assert.equal(published.length, 1);
});

test("a conventional UTF-8 JSON content type is accepted case-insensitively", async () => {
  let publishCount = 0;
  const handler = createHandler(async () => { publishCount += 1; });

  assert.deepEqual(
    await handler(request({ headers: { "Content-Type": "Application/JSON; Charset=UTF-8" } })),
    { statusCode: 204 },
  );
  assert.equal(publishCount, 1);
});

test("publisher failures return an opaque response without logging request or error data", async () => {
  const secret = "credential-secret-that-must-not-leak";
  const requestSecret = "private.example/customer-123";
  const calls = [];
  const originalConsoleMethods = {
    error: console.error,
    info: console.info,
    log: console.log,
    warn: console.warn,
  };
  for (const method of Object.keys(originalConsoleMethods)) {
    console[method] = (...args) => calls.push([method, ...args]);
  }

  try {
    const handler = createHandler(async () => { throw new Error(secret); });
    const response = await handler(request({
      body: JSON.stringify({ event: "page_view", locale: "en" }),
      headers: {
        "content-type": "application/json",
        referer: `https://${requestSecret}`,
        "user-agent": requestSecret,
      },
    }));

    assert.deepEqual(response, { statusCode: 503 });
    assert.doesNotMatch(JSON.stringify(response), new RegExp(`${secret}|${requestSecret}`));
    assert.deepEqual(calls, []);
  } finally {
    Object.assign(console, originalConsoleMethods);
  }
});
