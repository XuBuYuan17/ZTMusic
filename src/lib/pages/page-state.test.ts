import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import { stripTypeScriptTypes } from 'node:module'
import { createContext, runInContext } from 'node:vm'
const read = (path: string) => readFile(new URL(path, import.meta.url), 'utf8')
const [state, error, spinner, liked, recent, cloud, search] = await Promise.all([
  read('../components/ui/PageState.svelte'),read('../components/ui/ErrorBlock.svelte'),read('../components/Spinner.svelte'),
  read('./pc/Liked.svelte'),read('./pc/Recent.svelte'),read('./pc/CloudDisk.svelte'),read('./SearchPage.svelte')
])
for (const page of [liked,recent,cloud,search]) assert.ok(page.includes('<PageState'))
assert.ok(error.includes('<PageState') && state.includes("kind === 'error' ? 'alert' : 'status'"))
assert.ok(state.includes('disabled={retrying}') && state.includes('focus-visible'))
assert.ok(spinner.includes('prefers-reduced-motion: reduce'))
assert.match(recent, /\{:else if error\}\s*<ErrorBlock[\s\S]*?\{:else\}\s*<PageState/)
assert.match(cloud, /\{:else if error\}\s*<ErrorBlock[\s\S]*?\{:else\}\s*<PageState/)
assert.ok(liked.includes('<SongList skeleton'))
// Execute the actual cloud loading function with deferred API results.
const body = cloud.slice(cloud.indexOf('  async function load('),cloud.indexOf('  function playTrack('))
const ctx = createContext({
  auth:{isLoggedIn:true,user:{userId:1}}, tracks:[], loading:false, loadingMore:false, hasMore:false,
  error:'', pagingError:'', request:0, PAGE_SIZE:200, cloudSnapshot:null,
  cloudTracks:(p:any)=>p.data, cloudHasMore:(p:any)=>p.hasMore,
  ncm:{ userCloud: async()=>({data:[{id:1}],hasMore:true}) }
})
const load = runInContext(stripTypeScriptTypes(body)+'\nload',ctx)
await load()
assert.equal(ctx.tracks.length,1); assert.equal(ctx.cloudSnapshot.hasMore,true)
ctx.ncm.userCloud = async()=>{throw Error('offline')}
await load(false)
assert.equal(ctx.pagingError,'offline'); assert.equal(ctx.error,''); assert.equal(ctx.tracks.length,1)
ctx.ncm.userCloud = async()=>({data:[{id:2}],hasMore:false})
await load(false)
assert.equal(ctx.pagingError,''); assert.equal(ctx.tracks.length,2)
let resolve!: (p: any)=>void
ctx.ncm.userCloud = ()=>new Promise(r=>{resolve=r})
const late=load()
ctx.auth.user.userId=2
resolve({data:[{id:3}],hasMore:false}); await late
assert.equal(ctx.cloudSnapshot.userId,1,'late old account response cannot overwrite snapshot')
assert.equal(ctx.tracks.length,2)
console.log('page state: shared semantics, cloud failure recovery, cached pagination and account guard passed')

assert.ok(cloud.includes('if (cloudSnapshot && cloudSnapshot.userId === uid)'), 'cache access requires a non-null snapshot')
