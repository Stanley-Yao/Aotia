function handler(event) {
  var request = event.request;
  if (request.uri === '/') {
    return { statusCode: 308, statusDescription: 'Permanent Redirect', headers: { location: { value: '/en/' }, 'cache-control': { value: 'public, max-age=300' } } };
  }
  if (request.uri === '/en' || request.uri === '/en/' || request.uri === '/zh' || request.uri === '/zh/' || request.uri === '/en/help' || request.uri === '/en/help/' || request.uri === '/zh/help' || request.uri === '/zh/help/' || request.uri === '/en/privacy' || request.uri === '/en/privacy/' || request.uri === '/zh/privacy' || request.uri === '/zh/privacy/' || request.uri === '/en/purchase-success' || request.uri === '/en/purchase-success/' || request.uri === '/zh/purchase-success' || request.uri === '/zh/purchase-success/') {
    request.uri = request.uri.replace(/\/$/, '') + '/index.html';
  }
  return request;
}
