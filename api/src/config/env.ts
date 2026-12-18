import { z } from 'zod'

const emptyToUndefined = (value: unknown) => (value === '' ? undefined : value)

const nodeEnvSchema = z.preprocess(
  emptyToUndefined,
  z.enum(['development', 'test', 'production']).default('development'),
)
const portSchema = z.preprocess(emptyToUndefined, z.coerce.number().int().positive().default(4000))
const corsOriginSchema = z.preprocess(emptyToUndefined, z.string().min(1).default('http://localhost:5173'))
const requiredStringSchema = z.string().min(1)
const aiModeSchema = z.preprocess(emptyToUndefined, z.string().default('fake'))
const optionalStringSchema = z.string().optional()
const uploadDirSchema = z.preprocess(emptyToUndefined, z.string().min(1).default('/tmp/balcao/uploads'))
const triageIntervalSchema = z.preprocess(emptyToUndefined, z.coerce.number().int().positive().default(2000))

function required(name: 'DATABASE_URL' | 'JWT_SECRET'): string {
  const parsed = requiredStringSchema.safeParse(process.env[name])
  if (!parsed.success) {
    throw new Error(`Variável de ambiente obrigatória ausente: ${name}`)
  }
  return parsed.data
}

export const env = {
  get NODE_ENV() {
    return nodeEnvSchema.parse(process.env.NODE_ENV)
  },
  get PORT() {
    return portSchema.parse(process.env.PORT)
  },
  get CORS_ORIGIN() {
    return corsOriginSchema.parse(process.env.CORS_ORIGIN)
  },
  get DATABASE_URL() {
    return required('DATABASE_URL')
  },
  get JWT_SECRET() {
    return required('JWT_SECRET')
  },
  get AI_MODE() {
    return aiModeSchema.parse(process.env.AI_MODE)
  },
  get OPENAI_API_KEY() {
    return optionalStringSchema.parse(process.env.OPENAI_API_KEY)
  },
  get UPLOAD_DIR() {
    return uploadDirSchema.parse(process.env.UPLOAD_DIR)
  },
  get TRIAGE_INTERVAL_MS() {
    return triageIntervalSchema.parse(process.env.TRIAGE_INTERVAL_MS)
  },
}
