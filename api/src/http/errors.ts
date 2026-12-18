import { NextFunction, Request, Response } from 'express'
import { HttpError } from '../domain/errors'
import type { CurrentUser } from '../domain/ticket'

export interface AuthenticatedRequest extends Request {
  user: CurrentUser
}

export function asyncHandler(fn: (req: AuthenticatedRequest, res: Response, next: NextFunction) => Promise<unknown>) {
  return (req: Request, res: Response, next: NextFunction) => {
    fn(req as AuthenticatedRequest, res, next).catch(next)
  }
}

export function notFoundHandler(_req: Request, res: Response) {
  res.status(404).json({ error: 'not_found', message: 'Rota não encontrada' })
}

export function errorHandler(err: unknown, _req: Request, res: Response, _next: NextFunction) {
  void _next
  if (err instanceof HttpError) {
    return res.status(err.status).json({ error: err.code, message: err.message })
  }
  if (err instanceof Error && err.name === 'MulterError') {
    return res.status(422).json({ error: 'validation_error', message: err.message })
  }
  if (typeof err === 'object' && err !== null && 'type' in err && (err as { type?: unknown }).type === 'entity.parse.failed') {
    return res.status(400).json({ error: 'bad_request', message: 'JSON inválido' })
  }
  console.log('erro inesperado', err)
  res.status(500).json({ error: 'internal_error', message: 'Erro interno' })
}
