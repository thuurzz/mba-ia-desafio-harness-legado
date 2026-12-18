import { prisma } from './prisma'

type TicketCountRow<K extends string> = {
  value: K | null
  count: number
}

interface TicketStatsCounts {
  byStatus: Array<{ value: 'open' | 'in_progress' | 'resolved'; count: number }>
  byCategory: Array<TicketCountRow<'billing' | 'technical' | 'account' | 'other'>>
  byPriority: Array<TicketCountRow<'low' | 'medium' | 'high' | 'urgent'>>
}

export interface StatsRepository {
  getTicketCounts(): Promise<TicketStatsCounts>
}

class PrismaStatsRepository implements StatsRepository {
  async getTicketCounts(): Promise<TicketStatsCounts> {
    const [statusRows, categoryRows, priorityRows] = await Promise.all([
      prisma.ticket.groupBy({ by: ['status'], _count: { _all: true } }),
      prisma.ticket.groupBy({ by: ['category'], _count: { _all: true } }),
      prisma.ticket.groupBy({ by: ['priority'], _count: { _all: true } }),
    ])

    return {
      byStatus: statusRows.map((row) => ({ value: row.status, count: row._count._all })),
      byCategory: categoryRows.map((row) => ({ value: row.category, count: row._count._all })),
      byPriority: priorityRows.map((row) => ({ value: row.priority, count: row._count._all })),
    }
  }
}

export const statsRepository: StatsRepository = new PrismaStatsRepository()
