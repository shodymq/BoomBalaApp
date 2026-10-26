// Regression check for feature API adapter paths.
//
// httpClient (src/shared/api/httpClient.ts) prepends env.apiBaseUrl to every `path`,
// and the default base is '/api/v1' (src/shared/config/env.ts). Adapter paths must
// therefore be relative ('/admin/...'). A path that already starts with '/api/v1'
// produces a built URL like '/api/v1/api/v1/admin/...', which 404s.
//
// Run: npm run check:api-paths
// Static on purpose: no bundler, no auth/session stores, no network.

import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

// Keep in sync with the fallback in src/shared/config/env.ts.
const DEFAULT_API_BASE_URL = '/api/v1';
const featuresRoot = join(dirname(fileURLToPath(import.meta.url)), '..', 'src', 'features');

const failures = [];
let checkedPaths = 0;
let checkedFiles = 0;

for (const feature of readdirSync(featuresRoot)) {
  const apiDir = join(featuresRoot, feature, 'api');
  let files;
  try {
    files = readdirSync(apiDir).filter((file) => file.endsWith('.ts'));
  } catch {
    continue;
  }

  for (const file of files) {
    const relativeFile = `features/${feature}/api/${file}`;
    const source = readFileSync(join(apiDir, file), 'utf8');
    // Path strings in these adapters are either literals or module-level constants.
    const constants = new Map(
      [...source.matchAll(/const\s+(\w+)\s*=\s*'([^']*)'/g)].map(([, name, value]) => [name, value]),
    );
    // public* adapters call unauthenticated mobile routes (e.g. '/mobile/branches').
    const isAdminAdapter = !file.startsWith('public');
    checkedFiles += 1;

    for (const [, expression] of source.matchAll(/\bpath:\s*(`[^`]*`|'[^']*'|\w+)/g)) {
      const resolved = resolvePath(expression, constants);
      if (resolved === null) {
        failures.push(`${relativeFile}: cannot resolve path expression ${expression}`);
        continue;
      }
      checkedPaths += 1;

      const builtUrl = `${DEFAULT_API_BASE_URL}${resolved}`;
      if (builtUrl.includes(`${DEFAULT_API_BASE_URL}${DEFAULT_API_BASE_URL}`)) {
        failures.push(`${relativeFile}: built URL repeats the base path: ${builtUrl}`);
      } else if (isAdminAdapter && !resolved.startsWith('/admin/')) {
        failures.push(`${relativeFile}: admin adapter path must start with '/admin/': '${resolved}'`);
      }
    }
  }
}

if (failures.length > 0) {
  console.error(`check-api-paths: ${failures.length} problem(s) found`);
  for (const failure of failures) {
    console.error(`  - ${failure}`);
  }
  process.exit(1);
}

console.log(`check-api-paths: OK (${checkedPaths} paths in ${checkedFiles} adapter files)`);

// Returns the path value with ${CONSTANT} interpolations resolved, or null if the
// leading segment cannot be resolved (so an unknown path fails loudly, not silently).
function resolvePath(expression, constants) {
  if (expression.startsWith("'")) {
    return expression.slice(1, -1);
  }
  if (expression.startsWith('`')) {
    const template = expression.slice(1, -1);
    if (template.startsWith('${')) {
      const leadingName = template.match(/^\$\{(\w+)\}/)?.[1];
      if (!constants.has(leadingName)) {
        return null;
      }
    }
    return template.replace(/\$\{(\w+)\}/g, (match, name) =>
      constants.has(name) ? constants.get(name) : '<dynamic>',
    );
  }
  return constants.has(expression) ? constants.get(expression) : null;
}
