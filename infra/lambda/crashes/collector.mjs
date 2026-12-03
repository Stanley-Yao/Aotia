const MAX_BODY_BYTES = 16384;
const version = value => typeof value === 'string' && /^\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(value);
const integer = (value, max) => Number.isSafeInteger(value) && value >= 0 && value <= max;
const exact = (value, keys) => value && typeof value === 'object' && !Array.isArray(value) && Object.keys(value).length === keys.length && Object.keys(value).every(key => keys.includes(key));
const response = (statusCode, body) => ({ statusCode, headers: { 'content-type': 'application/json', 'cache-control': 'no-store' }, body: JSON.stringify(body) });

export function createCrashHandler(logReport) {
  return async event => {
    if (event.requestContext?.http?.method !== 'POST') return response(405, { error: 'method_not_allowed' });
    if (event.rawPath !== '/diagnostics/crash') return response(404, { error: 'not_found' });
    const headers = Object.fromEntries(Object.entries(event.headers ?? {}).map(([key, value]) => [key.toLowerCase(), value]));
    if (event.rawQueryString || headers.cookie !== undefined || headers.authorization !== undefined ||
        (event.cookies !== undefined && (!Array.isArray(event.cookies) || event.cookies.length > 0))) return response(400, { error: 'unexpected_metadata' });
    if (typeof headers['content-type'] !== 'string' || headers['content-type'].split(';')[0].trim().toLowerCase() !== 'application/json') return response(415, { error: 'json_required' });
    if (typeof event.body !== 'string') return response(400, { error: 'invalid_report' });
    if (event.body.length > (event.isBase64Encoded ? 21848 : MAX_BODY_BYTES)) return response(413, { error: 'report_too_large' });
    const raw = Buffer.from(event.body, event.isBase64Encoded ? 'base64' : 'utf8');
    if (raw.length > MAX_BODY_BYTES) return response(413, { error: 'report_too_large' });
    let report;
    try { report = JSON.parse(raw.toString('utf8')); } catch { return response(400, { error: 'invalid_report' }); }
    if (!exact(report, ['v', 'appVersion', 'build', 'osVersion', 'architecture', 'exceptionType', 'signal', 'frames']) || report.v !== 1 ||
        !version(report.appVersion) || !version(report.osVersion) || typeof report.build !== 'string' || !/^[1-9]\d{0,7}$/.test(report.build) ||
        !['arm64', 'x86_64'].includes(report.architecture) || !integer(report.exceptionType, 32) || !integer(report.signal, 64) ||
        !Array.isArray(report.frames) || report.frames.length > 64 || !report.frames.every(frame =>
          exact(frame, ['module', 'binaryUUID', 'offset']) && ['app', 'sparkle'].includes(frame.module) &&
          typeof frame.binaryUUID === 'string' && /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(frame.binaryUUID) && integer(frame.offset, 2 ** 40))) {
      return response(400, { error: 'invalid_report' });
    }
    // Reconstruct the allowlist; never log the HTTP event, headers or context.
    const safe = { v: 1, appVersion: report.appVersion, build: report.build, osVersion: report.osVersion,
      architecture: report.architecture, exceptionType: report.exceptionType, signal: report.signal,
      frames: report.frames.map(frame => ({ module: frame.module, binaryUUID: frame.binaryUUID.toUpperCase(), offset: frame.offset })) };
    try { await logReport(safe); } catch { return response(503, { error: 'service_unavailable' }); }
    return response(202, { accepted: true });
  };
}
