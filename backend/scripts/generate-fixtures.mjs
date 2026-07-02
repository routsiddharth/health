#!/usr/bin/env node
// Regenerates contracts/fixtures/*.json from contracts/openapi.yaml's
// `examples`. One file per operationId: { request, responses: { <status>: body } }.
// The iOS mock client reads these directly — no live backend required.
import { readFileSync, writeFileSync, mkdirSync, readdirSync, rmSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import yaml from 'js-yaml'

const here = dirname(fileURLToPath(import.meta.url))
const backendRoot = join(here, '..')
const specPath = join(backendRoot, 'contracts', 'openapi.yaml')
const fixturesDir = join(backendRoot, 'contracts', 'fixtures')

const spec = yaml.load(readFileSync(specPath, 'utf8'))

function firstExampleValue(content) {
  if (!content?.['application/json']) return undefined
  const media = content['application/json']
  if (media.examples) {
    const first = Object.values(media.examples)[0]
    return first?.value
  }
  if (media.example !== undefined) return media.example
  return undefined
}

rmSync(fixturesDir, { recursive: true, force: true })
mkdirSync(fixturesDir, { recursive: true })

let written = 0
for (const [urlPath, methods] of Object.entries(spec.paths ?? {})) {
  for (const [method, op] of Object.entries(methods)) {
    if (!op.operationId) continue

    const fixture = { path: urlPath, method: method.toUpperCase(), request: undefined, responses: {} }

    const requestExample = firstExampleValue(op.requestBody?.content)
    if (requestExample !== undefined) fixture.request = requestExample

    for (const [status, response] of Object.entries(op.responses ?? {})) {
      const resolved = response.$ref
        ? resolveRef(spec, response.$ref)
        : response
      const value = firstExampleValue(resolved.content)
      if (value !== undefined) fixture.responses[status] = value
    }

    writeFileSync(
      join(fixturesDir, `${op.operationId}.json`),
      JSON.stringify(fixture, null, 2) + '\n',
    )
    written += 1
  }
}

function resolveRef(root, ref) {
  const parts = ref.replace(/^#\//, '').split('/')
  return parts.reduce((node, key) => node?.[key], root)
}

console.log(`Wrote ${written} fixture(s) to ${fixturesDir.replace(backendRoot + '/', '')}/`)
console.log(readdirSync(fixturesDir).map((f) => `  ${f}`).join('\n'))
