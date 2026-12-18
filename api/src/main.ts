import { env } from './config/env'
import { app } from './http/app'

const port = env.PORT

app.listen(port, () => {
  console.log(`API rodando em http://localhost:${port}`)
})
