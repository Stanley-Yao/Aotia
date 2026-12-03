const ALLOWED_EVENTS = new Set(["page_view", "download_click", "checkout_click"]);
const ALLOWED_LOCALES = new Set(["en", "zh"]);
const MAX_BODY_BYTES = 256;

function response(statusCode) {
  return { statusCode };
}

function contentType(headers) {
  if (!headers || typeof headers !== "object" || Array.isArray(headers)) {
    return undefined;
  }

  for (const [name, value] of Object.entries(headers)) {
    if (name.toLowerCase() === "content-type") {
      return value;
    }
  }
  return undefined;
}

function isJsonContentType(value) {
  return typeof value === "string"
    && /^application\/json(?:\s*;\s*charset=utf-8)?$/i.test(value.trim());
}

function decodeBody(request) {
  if (typeof request.body !== "string") {
    return { error: 400 };
  }

  if (request.isBase64Encoded !== true) {
    if (request.isBase64Encoded !== false && request.isBase64Encoded !== undefined) {
      return { error: 400 };
    }
    if (Buffer.byteLength(request.body, "utf8") > MAX_BODY_BYTES) {
      return { error: 413 };
    }
    return { body: request.body };
  }

  if (
    request.body.length % 4 !== 0
    || !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(request.body)
  ) {
    return { error: 400 };
  }

  const bytes = Buffer.from(request.body, "base64");
  if (bytes.byteLength > MAX_BODY_BYTES) {
    return { error: 413 };
  }

  try {
    return { body: new TextDecoder("utf-8", { fatal: true }).decode(bytes) };
  } catch {
    return { error: 400 };
  }
}

function parsePayload(body) {
  let payload;
  try {
    payload = JSON.parse(body);
  } catch {
    return undefined;
  }

  if (payload === null || typeof payload !== "object" || Array.isArray(payload)) {
    return undefined;
  }

  const keys = Object.keys(payload);
  if (keys.length !== 2 || !keys.includes("event") || !keys.includes("locale")) {
    return undefined;
  }
  if (!ALLOWED_EVENTS.has(payload.event) || !ALLOWED_LOCALES.has(payload.locale)) {
    return undefined;
  }
  return payload;
}

export function createHandler(publish) {
  return async (request) => {
    if (!request || typeof request !== "object" || request.version !== "2.0") {
      return response(400);
    }
    if (request.requestContext?.http?.method !== "POST") {
      return response(405);
    }
    if (request.rawQueryString !== "") {
      return response(400);
    }
    if (!isJsonContentType(contentType(request.headers))) {
      return response(415);
    }

    const decoded = decodeBody(request);
    if (decoded.error) {
      return response(decoded.error);
    }
    const payload = parsePayload(decoded.body);
    if (!payload) {
      return response(400);
    }

    const metric = {
      Namespace: "AITranslator/Website",
      MetricData: [
        {
          MetricName: "EventCount",
          Value: 1,
          Unit: "Count",
          Dimensions: [
            { Name: "Event", Value: payload.event },
            { Name: "Locale", Value: payload.locale },
          ],
        },
      ],
    };

    try {
      await publish(metric);
    } catch {
      return response(503);
    }

    return response(204);
  };
}
