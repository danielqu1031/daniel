const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const scan = fs.readFileSync('Resources/scan.js','utf8');
const link = {href:'https://www.douyin.com/video/123/?from=fixture',querySelector:()=>({alt:'示例标题'})};
const list = {isConnected:true, getClientRects:()=>[1], scrollTop:0, scrollHeight:900, clientHeight:300,
  querySelectorAll:()=>[link],getAttribute:()=> 'user-collect-list',scrollBy(_,dy){this.scrollTop += dy;}};
const env = {location:new URL('https://www.douyin.com/user/self'),window:{shelfSource:'收藏'},
  document:{querySelectorAll:()=>[list]},getComputedStyle:()=>({overflowY:'auto'}),URL};
const read = () => vm.runInNewContext(scan,env);
assert.equal(read().rows[0].url,'https://www.douyin.com/video/123');
assert.ok(list.scrollTop > 0);
env.window.shelfSource = '喜欢';
assert.ok(read().error);
env.window.shelfList = list; env.window.shelfConfirmedSource = '喜欢';
assert.equal(read().rows.length,1);
env.location = new URL('https://www.douyin.com/jingxuan');
assert.ok(read().error);
console.log('通过：限定列表、作品地址规范化、滚动和来源检查。');
