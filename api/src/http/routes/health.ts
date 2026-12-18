import { Router } from 'express'
import { healthService } from '../../services/container'

const router = Router()

router.get('/', async (_req, res) => {
  try {
    res.json(await healthService.check())
  } catch (err) {
    console.log('health: banco fora', err)
    res.status(503).json({ error: 'db_unavailable', message: 'Banco de dados não responde' })
  }
})

export default router
