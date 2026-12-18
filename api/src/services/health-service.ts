import type { HealthRepository } from '../repositories/health-repository'

export class HealthService {
  constructor(private health: HealthRepository) {}

  async check() {
    await this.health.ping()
    return { status: 'ok', db: 'ok' }
  }
}
