"use strict";
// This program receives only the allowlisted in-memory ZIP. It never writes plaintext.
const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
function seal(payload, publicKey) {
  const key = crypto.createPublicKey(publicKey);
  if (key.asymmetricKeyType !== "rsa" || key.asymmetricKeyDetails.modulusLength < 2048) {
    throw new Error("invalid recipient");
  }
  if (payload.length < 4 || payload.length > 150 * 1024 * 1024 || payload.readUInt32LE(0) !== 0x04034b50) {
    throw new Error("unexpected input");
  }
  const aes = crypto.randomBytes(32);
  try {
    const iv = crypto.randomBytes(12);
    const enc = crypto.createCipheriv("aes-256-gcm", aes, iv, { authTagLength: 16 });
    const data = Buffer.concat([enc.update(payload), enc.final()]);
    const wrapped = crypto.publicEncrypt({key, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: "sha256"}, aes);
    return {version: 1, wrappedKey: wrapped.toString("base64"), iv: iv.toString("base64"),
            tag: enc.getAuthTag().toString("base64"), ciphertext: data.toString("base64")};
  } finally { aes.fill(0); }
}
if (require.main === module) {
  const pem = fs.readFileSync(path.join(__dirname, "public.pem"));
  const expected = "af1f861b1f55777379a8d334d2becff9ac036f821cc6dbc19ccad572a00e3189";
  const normalized = pem.toString("ascii").replace(/\r\n/g, "\n");
  if (![pem, normalized, normalized.replace(/\n/g, "\r\n")].some(
      bytes => crypto.createHash("sha256").update(bytes).digest("hex") === expected)) throw new Error("recipient mismatch");
  const packet = seal(fs.readFileSync(0), pem);
  fs.writeFileSync(process.argv[2], JSON.stringify(packet), {flag: "wx", mode: 0o600});
}
module.exports = seal;
