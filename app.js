const http = require('node:http')
const version = process.env.VERSION || 'dev'
const title = (process.env.TITLE || 'Cats vs Dogs').replace(/[<>&]/g,'')
let requests = 0, db
const votes = {cats:0,dogs:0}
async function route(method,path){
  if(path==='/health') return [200,'text/plain','ok '+version]
  if(path==='/metrics') return [200,'text/plain; version=0.0.4',
    '# TYPE app_requests_total counter\napp_requests_total '+requests+'\nprocess_resident_memory_bytes '+process.memoryUsage().rss+'\n']
  requests++
  const choice = /^\/vote\/(cats|dogs)$/.exec(path)?.[1]
  if(method==='POST' && choice){
    if(db) await db.updateOne({_id:'poll'},{$inc:{[choice]:1}},{upsert:true})
    else votes[choice]++
    return [303,'text/plain','']
  }
  if(path!=='/' || method!=='GET') return [404,'text/plain','Not found']
  const counts = db ? await db.findOne({_id:'poll'}) : votes
  return [200,'text/html; charset=utf-8',`<!doctype html><meta name="viewport" content="width=device-width"><title>${title}</title>
  <style>body{background:#f8f3e9;color:#183e39;text-align:center;font:18px system-ui;margin:12vh auto}h1{font-size:clamp(38px,7vw,78px);margin:16px}form{display:inline-block}button{cursor:pointer;background:#ffe1ac;border:0;border-radius:24px;padding:32px 6vw;margin:8px;font:bold 24px system-ui;color:inherit}form+form button{background:#b8dfcf}strong{display:block;font-size:70px}small{display:block;margin:28px}</style>
  COMMUNITY POLL<h1>${title}</h1><p>Choose your favourite</p>
  ${['cats','dogs'].map((c,i)=>`<form method="post" action="/vote/${c}"><button><strong>${i?'🐶':'🐱'}</strong>Vote ${c}<br>${counts?.[c]||0} votes</button></form>`).join('')}
  <small>Build ${version} · ${db?'MongoDB':'Local pod tally'}</small>`]
}
async function start(){
  if(process.env.MONGO_URL){
    const client = await new (require('mongodb').MongoClient)(process.env.MONGO_URL).connect()
    db = client.db('pets').collection('votes')
  }
  http.createServer(async(req,res)=>{
    try{
      const [code,type,body]=await route(req.method,req.url)
      if(code===303) res.setHeader('Location','/')
      res.writeHead(code,{'Content-Type':type}).end(body)
    }catch{res.writeHead(503).end('Unavailable')}
  }).listen(3000)
}
if(require.main===module) start()
module.exports=route
