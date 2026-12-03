#!/bin/zsh
set -eu
PROJECT_ROOT="${0:A:h:h}"
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT
node --input-type=module - "$PROJECT_ROOT/infra/lambda/licensing/service.mjs" "$TEST_DIR/node-license.json" <<'JS'
import { createPublicKey, randomBytes } from 'node:crypto';
import { writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
const { activationCode, createLicenseService, hash, signingKey } = await import(pathToFileURL(process.argv[2]));
const seed = randomBytes(32).toString('base64');
const code = activationCode(seed, 'cs_test_swift_integration');
const deviceId = hash('ephemeral-integration-device');
const licenseId = 'aot_node_swift_integration';
const service = createLicenseService({
  config: { environment: 'sandbox', prices: [{ id: 'price_swift_integration', amount: 499, seats: 1 }] }, seed, now: () => 1800000000,
  store: { activate: async (codeHash, device) => {
    assert.equal(codeHash, hash(code));
    assert.equal(device, deviceId);
    return { licenseId };
  } },
});
const { license } = await service.activate({ activationCode: code, deviceId });
const publicDER = createPublicKey(signingKey(seed)).export({ format: 'der', type: 'spki' });
assert.equal(publicDER.subarray(0, 12).toString('hex'), '302a300506032b6570032100');
const publicKeyBase64 = publicDER.subarray(12).toString('base64');
// Only the public key and signed wire response leave memory; no real configuration is read.
writeFileSync(process.argv[3], JSON.stringify({ publicKeyBase64, license, deviceId, licenseId }), { mode: 0o600 });
JS
xcrun swiftc -parse-as-library -strict-concurrency=complete -warnings-as-errors \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseConfiguration.swift" \
  "$PROJECT_ROOT/OfflineTranslatorPOC/LicenseManager.swift" \
  "$PROJECT_ROOT/Tests/LicenseTests.swift" \
  -o "$TEST_DIR/license-tests"
"$TEST_DIR/license-tests" "$TEST_DIR/node-license.json"
