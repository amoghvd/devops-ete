const route=require('./app'), assert=require('node:assert/strict')
;(async()=>{
 for(const [method,url,status,match] of [
 ['GET','/health',200,/ok/],['GET','/',200,/0 votes/],
 ['POST','/vote/cats',303,/^$/],['GET','/',200,/Vote cats<br>1 votes/],
 ['POST','/vote/dogs',303,/^$/],['GET','/',200,/Vote dogs<br>1 votes/],
 ['POST','/vote/fish',404,/Not found/],['GET','/metrics',200,/app_requests_total 6\nprocess_resident_memory_bytes \d+/]
 ]){
   const [code,,body]=await route(method,url)
   assert.equal(code,status)
   assert.match(body,match)
   console.log('PASS',method,url,status)
 }
})()
