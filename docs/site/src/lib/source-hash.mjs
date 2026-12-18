// @ts-check
// The `sourceHash` of a translated page is the git blob SHA of the English
// page it was translated from, the value `git hash-object <file>` prints. The
// build compares it with the blob SHA of the English file as it is now to
// decide whether the translation is out of date, and
// scripts/translation-status.mjs does the same for its report.
import { createHash } from 'node:crypto';

/** Matches a valid `sourceHash` value. */
export const SOURCE_HASH_PATTERN = /^[0-9a-f]{40}$/;

/**
 * Git blob SHA-1 of a file's content: sha1("blob <byte length>\0" + content).
 *
 * .gitattributes stores text files with LF endings (`* text=auto eol=lf`) and
 * `git hash-object` hashes the normalized content, so CRLF pairs an editor
 * may have written are turned into LF first.
 *
 * @param {Uint8Array} content
 * @returns {string} 40 lowercase hex characters
 */
export function gitBlobSha(content) {
  let bytes = Buffer.from(content);
  if (bytes.includes('\r\n')) {
    // latin1 maps every byte to one char and back, so this is byte-exact.
    bytes = Buffer.from(bytes.toString('latin1').replaceAll('\r\n', '\n'), 'latin1');
  }
  return createHash('sha1').update(`blob ${bytes.length}\0`).update(bytes).digest('hex');
}
