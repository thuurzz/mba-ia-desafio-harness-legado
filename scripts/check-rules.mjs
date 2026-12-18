import fs from 'node:fs'
import path from 'node:path'
import { createRequire } from 'node:module'

const root = path.resolve(process.argv[2] || process.cwd())
const require = createRequire(import.meta.url)
const ts = require(path.join(root, 'api', 'node_modules', 'typescript'))

const SOURCE_EXTS = new Set(['.ts', '.tsx', '.mts', '.cts', '.js', '.jsx', '.mjs', '.cjs'])
const IGNORED_DIRS = new Set(['node_modules', 'dist', '.git', '.balcao'])

const DEFAULT_SECRET_RE =
  /^(dev[-_]?secret|secret|change[-_]?me|default[-_]?secret|test[-_]?secret|super[-_]?secret|my[-_]?secret|jwt[-_]?secret|fallback[-_]?secret|insecure[-_]?secret|local[-_]?secret|123456)$/i
const SECRET_IDENT_RE = /secret|jwt/i

function toPosix(p) {
  return p.split(path.sep).join('/')
}

function relFromRoot(absPath) {
  return toPosix(path.relative(root, absPath))
}

function isInsideDir(relPath, dirRel) {
  return relPath === dirRel || relPath.startsWith(dirRel + '/')
}

function walk(dirAbs, out = []) {
  if (!fs.existsSync(dirAbs)) return out
  for (const entry of fs.readdirSync(dirAbs, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (IGNORED_DIRS.has(entry.name)) continue
      walk(path.join(dirAbs, entry.name), out)
    } else if (entry.isFile() && SOURCE_EXTS.has(path.extname(entry.name))) {
      out.push(path.join(dirAbs, entry.name))
    }
  }
  return out
}

function scriptKindFor(fileAbs) {
  const ext = path.extname(fileAbs)
  if (ext === '.tsx') return ts.ScriptKind.TSX
  if (ext === '.jsx') return ts.ScriptKind.JSX
  if (ext === '.js' || ext === '.mjs' || ext === '.cjs') return ts.ScriptKind.JS
  return ts.ScriptKind.TS
}

const astCache = new Map()
function parseFile(fileAbs) {
  let sf = astCache.get(fileAbs)
  if (!sf) {
    const content = fs.readFileSync(fileAbs, 'utf8')
    sf = ts.createSourceFile(fileAbs, content, ts.ScriptTarget.Latest, true, scriptKindFor(fileAbs))
    astCache.set(fileAbs, sf)
  }
  return sf
}

function resolveSpecifier(fileAbs, specifier) {
  if (
    specifier.startsWith('./') ||
    specifier.startsWith('../') ||
    specifier === '.' ||
    specifier === '..'
  ) {
    return relFromRoot(path.resolve(path.dirname(fileAbs), specifier))
  }
  if (path.isAbsolute(specifier)) {
    return relFromRoot(path.normalize(specifier))
  }
  return null
}

function isPackage(specifier, pkg) {
  return specifier === pkg || specifier.startsWith(pkg + '/')
}

function getModuleSpecifiers(sf) {
  const specs = []
  function visit(node) {
    if (ts.isImportDeclaration(node) && ts.isStringLiteralLike(node.moduleSpecifier)) {
      specs.push(node.moduleSpecifier.text)
    } else if (
      ts.isExportDeclaration(node) &&
      node.moduleSpecifier &&
      ts.isStringLiteralLike(node.moduleSpecifier)
    ) {
      specs.push(node.moduleSpecifier.text)
    } else if (
      ts.isImportEqualsDeclaration(node) &&
      ts.isExternalModuleReference(node.moduleReference) &&
      ts.isStringLiteralLike(node.moduleReference.expression)
    ) {
      specs.push(node.moduleReference.expression.text)
    } else if (ts.isCallExpression(node) && node.arguments.length >= 1) {
      const arg = node.arguments[0]
      if (
        (node.expression.kind === ts.SyntaxKind.ImportKeyword ||
          (ts.isIdentifier(node.expression) && node.expression.text === 'require')) &&
        ts.isStringLiteralLike(arg)
      ) {
        specs.push(arg.text)
      }
    } else if (
      ts.isImportTypeNode(node) &&
      ts.isLiteralTypeNode(node.argument) &&
      ts.isStringLiteralLike(node.argument.literal)
    ) {
      specs.push(node.argument.literal.text)
    }
    ts.forEachChild(node, visit)
  }
  visit(sf)
  return specs
}

function isProcessExpr(expr) {
  if (ts.isIdentifier(expr) && expr.text === 'process') return true
  if (
    ts.isPropertyAccessExpression(expr) &&
    ts.isIdentifier(expr.expression) &&
    (expr.expression.text === 'globalThis' || expr.expression.text === 'global') &&
    expr.name.text === 'process'
  ) {
    return true
  }
  return false
}

function isImportMetaExpr(expr) {
  return (
    ts.isMetaProperty(expr) &&
    expr.keywordToken === ts.SyntaxKind.ImportKeyword &&
    expr.name.text === 'meta'
  )
}

function hasObjectBindingProp(pattern, propName) {
  if (!ts.isObjectBindingPattern(pattern)) return false
  for (const el of pattern.elements) {
    if (el.propertyName) {
      if (
        (ts.isIdentifier(el.propertyName) || ts.isStringLiteralLike(el.propertyName)) &&
        el.propertyName.text === propName
      ) {
        return true
      }
    } else if (ts.isIdentifier(el.name) && el.name.text === propName) {
      return true
    }
  }
  return false
}

function hasMemberEnv(sf, matchTarget) {
  let found = false
  function visit(node) {
    if (found) return
    if (
      ts.isPropertyAccessExpression(node) &&
      matchTarget(node.expression) &&
      node.name.text === 'env'
    ) {
      found = true
      return
    }
    if (
      ts.isElementAccessExpression(node) &&
      matchTarget(node.expression) &&
      node.argumentExpression &&
      ts.isStringLiteralLike(node.argumentExpression) &&
      node.argumentExpression.text === 'env'
    ) {
      found = true
      return
    }
    if (
      ts.isVariableDeclaration(node) &&
      node.initializer &&
      matchTarget(node.initializer) &&
      hasObjectBindingProp(node.name, 'env')
    ) {
      found = true
      return
    }
    ts.forEachChild(node, visit)
  }
  visit(sf)
  return found
}

function hasNewPrismaClient(sf) {
  const localNames = new Set(['PrismaClient'])
  for (const stmt of sf.statements) {
    if (
      ts.isImportDeclaration(stmt) &&
      ts.isStringLiteralLike(stmt.moduleSpecifier) &&
      isPackage(stmt.moduleSpecifier.text, '@prisma/client') &&
      stmt.importClause?.namedBindings &&
      ts.isNamedImports(stmt.importClause.namedBindings)
    ) {
      for (const el of stmt.importClause.namedBindings.elements) {
        const imported = el.propertyName ? el.propertyName.text : el.name.text
        if (imported === 'PrismaClient') {
          localNames.add(el.name.text)
        }
      }
    }
  }

  let found = false
  function visit(node) {
    if (found) return
    if (ts.isNewExpression(node)) {
      const expr = node.expression
      if (ts.isIdentifier(expr) && localNames.has(expr.text)) {
        found = true
        return
      }
      if (ts.isPropertyAccessExpression(expr) && expr.name.text === 'PrismaClient') {
        found = true
        return
      }
    }
    ts.forEachChild(node, visit)
  }
  visit(sf)
  return found
}

function getStaticString(node) {
  if (!node) return null
  if (ts.isParenthesizedExpression(node)) return getStaticString(node.expression)
  if (ts.isAsExpression(node) || ts.isSatisfiesExpression(node)) {
    return getStaticString(node.expression)
  }
  if (ts.isStringLiteralLike(node)) return node.text
  return null
}

function isHardcodedStringExpr(node) {
  if (!node) return false
  if (ts.isParenthesizedExpression(node)) return isHardcodedStringExpr(node.expression)
  if (ts.isAsExpression(node) || ts.isSatisfiesExpression(node)) {
    return isHardcodedStringExpr(node.expression)
  }
  return ts.isStringLiteralLike(node) || ts.isTemplateExpression(node)
}

function subtreeReferencesJwtSecret(node) {
  let found = false
  function visit(n) {
    if (found) return
    if (ts.isIdentifier(n) && n.text === 'JWT_SECRET') {
      found = true
      return
    }
    if (ts.isStringLiteralLike(n) && n.text === 'JWT_SECRET') {
      found = true
      return
    }
    ts.forEachChild(n, visit)
  }
  visit(node)
  return found
}

function hasDefaultCallWithString(node) {
  let found = false
  function visit(n) {
    if (found) return
    if (
      ts.isCallExpression(n) &&
      ts.isPropertyAccessExpression(n.expression) &&
      n.expression.name.text === 'default' &&
      n.arguments.length >= 1 &&
      isHardcodedStringExpr(n.arguments[0])
    ) {
      found = true
      return
    }
    ts.forEachChild(n, visit)
  }
  visit(node)
  return found
}

function hasHardcodedJwtSecretFallback(sf) {
  let found = false
  function visit(node) {
    if (found) return

    if (
      ts.isBinaryExpression(node) &&
      (node.operatorToken.kind === ts.SyntaxKind.BarBarToken ||
        node.operatorToken.kind === ts.SyntaxKind.QuestionQuestionToken)
    ) {
      if (subtreeReferencesJwtSecret(node.left) && isHardcodedStringExpr(node.right)) {
        found = true
        return
      }
      const rightStr = getStaticString(node.right)
      if (rightStr !== null && DEFAULT_SECRET_RE.test(rightStr.trim())) {
        found = true
        return
      }
    }

    if (
      ts.isConditionalExpression(node) &&
      subtreeReferencesJwtSecret(node.condition) &&
      (isHardcodedStringExpr(node.whenTrue) || isHardcodedStringExpr(node.whenFalse))
    ) {
      found = true
      return
    }

    if (ts.isPropertyAssignment(node) && node.name) {
      const propName =
        ts.isIdentifier(node.name) || ts.isStringLiteralLike(node.name) ? node.name.text : ''
      if (propName === 'JWT_SECRET') {
        if (isHardcodedStringExpr(node.initializer) || hasDefaultCallWithString(node.initializer)) {
          found = true
          return
        }
      }
    }

    if (ts.isVariableDeclaration(node) && ts.isIdentifier(node.name) && node.initializer) {
      if (SECRET_IDENT_RE.test(node.name.text)) {
        const val = getStaticString(node.initializer)
        if (val !== null && DEFAULT_SECRET_RE.test(val.trim())) {
          found = true
          return
        }
      }
    }

    ts.forEachChild(node, visit)
  }
  visit(sf)
  return found
}

const violations = new Set()
function add(rule, relPath) {
  violations.add(`${rule} ${relPath}`)
}

const apiSrc = path.join(root, 'api', 'src')
const webDir = path.join(root, 'web')
const webSrc = path.join(root, 'web', 'src')

const apiSrcFiles = walk(apiSrc)
const webFiles = walk(webDir)
const webSrcFiles = walk(webSrc)

// G4: Nothing in api/src/http/ imports @prisma/client or api/src/repositories/
for (const fileAbs of apiSrcFiles) {
  const rel = relFromRoot(fileAbs)
  if (!isInsideDir(rel, 'api/src/http')) continue
  const sf = parseFile(fileAbs)
  for (const spec of getModuleSpecifiers(sf)) {
    const resolved = resolveSpecifier(fileAbs, spec)
    if (
      isPackage(spec, '@prisma/client') ||
      (resolved && isInsideDir(resolved, 'api/src/repositories')) ||
      spec === 'src/repositories' ||
      spec.startsWith('src/repositories/')
    ) {
      add('G4', rel)
      break
    }
  }
}

// G5: process.env only in api/src/config/; import.meta.env only in web/src/config/
for (const fileAbs of apiSrcFiles) {
  const rel = relFromRoot(fileAbs)
  if (isInsideDir(rel, 'api/src/config')) continue
  if (hasMemberEnv(parseFile(fileAbs), isProcessExpr)) {
    add('G5', rel)
  }
}
for (const fileAbs of webSrcFiles) {
  const rel = relFromRoot(fileAbs)
  if (isInsideDir(rel, 'web/src/config')) continue
  if (hasMemberEnv(parseFile(fileAbs), isImportMetaExpr)) {
    add('G5', rel)
  }
}

// G6: Nothing in api/src/services/ imports express, multer, or api/src/http/ (incl. import type)
for (const fileAbs of apiSrcFiles) {
  const rel = relFromRoot(fileAbs)
  if (!isInsideDir(rel, 'api/src/services')) continue
  const sf = parseFile(fileAbs)
  for (const spec of getModuleSpecifiers(sf)) {
    const resolved = resolveSpecifier(fileAbs, spec)
    if (
      isPackage(spec, 'express') ||
      isPackage(spec, 'multer') ||
      (resolved && isInsideDir(resolved, 'api/src/http')) ||
      spec === 'src/http' ||
      spec.startsWith('src/http/')
    ) {
      add('G6', rel)
      break
    }
  }
}

// G7: openai package only imported in api/src/integrations/
for (const fileAbs of [...apiSrcFiles, ...webSrcFiles]) {
  const rel = relFromRoot(fileAbs)
  if (isInsideDir(rel, 'api/src/integrations')) continue
  const sf = parseFile(fileAbs)
  for (const spec of getModuleSpecifiers(sf)) {
    if (isPackage(spec, 'openai')) {
      add('G7', rel)
      break
    }
  }
}

// G8: Nothing in web/ imports files from api/ (incl. import type)
for (const fileAbs of webFiles) {
  const rel = relFromRoot(fileAbs)
  const sf = parseFile(fileAbs)
  for (const spec of getModuleSpecifiers(sf)) {
    const resolved = resolveSpecifier(fileAbs, spec)
    if ((resolved && isInsideDir(resolved, 'api')) || isPackage(spec, 'api')) {
      add('G8', rel)
      break
    }
  }
}

// R1: new PrismaClient( only allowed in api/src/repositories/prisma.ts
for (const fileAbs of apiSrcFiles) {
  const rel = relFromRoot(fileAbs)
  if (rel === 'api/src/repositories/prisma.ts') continue
  if (hasNewPrismaClient(parseFile(fileAbs))) {
    add('R1', rel)
  }
}

// R2: JWT_SECRET cannot have hardcoded fallback (e.g. process.env.JWT_SECRET || 'dev-secret')
for (const fileAbs of apiSrcFiles) {
  const rel = relFromRoot(fileAbs)
  if (hasHardcodedJwtSecretFallback(parseFile(fileAbs))) {
    add('R2', rel)
  }
}

for (const line of [...violations].sort()) {
  process.stdout.write(line + '\n')
}
