import { registerHooks } from 'node:module';
import { existsSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';
import path from 'node:path';

/**
 * Resolves ArkTS-style extensionless relative imports (e.g., './Encoding' -> './Encoding.ts')
 * so Node.js 24 can execute unit tests directly against core/src/main/ets/*.ts without any build step.
 */
registerHooks({
  resolve(specifier, context, nextResolve) {
    if (
      (specifier.startsWith('./') || specifier.startsWith('../')) &&
      !path.extname(specifier) &&
      context.parentURL
    ) {
      const parentDir = path.dirname(fileURLToPath(context.parentURL));
      const candidateTs = path.resolve(parentDir, `${specifier}.ts`);
      if (existsSync(candidateTs)) {
        return {
          url: pathToFileURL(candidateTs).href,
          shortCircuit: true
        };
      }
      const candidateIndexTs = path.resolve(parentDir, specifier, 'index.ts');
      if (existsSync(candidateIndexTs)) {
        return {
          url: pathToFileURL(candidateIndexTs).href,
          shortCircuit: true
        };
      }
    }
    return nextResolve(specifier, context);
  }
});
