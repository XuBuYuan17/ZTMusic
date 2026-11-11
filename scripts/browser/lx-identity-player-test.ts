import { player } from '../../src/lib/stores/player.svelte.ts'

const output = document.querySelector('#result')!
player.playTrack({ id: 186016, name: '晴天', ar: [{ id: 6452, name: '周杰伦' }], al: { name: '叶惠美' }, dt: 269000 }, 0)
const started = Date.now()
const timer = setInterval(() => {
  if (player.error) {
    clearInterval(timer)
    output.textContent = player.error.includes('音源未找到原曲，网易云也未返回可播放地址')
      ? 'PASS: the actual player checked the original ID and reported that neither source returned a playable URL.'
      : `UNVERIFIED: the source returned another error: ${player.error}`
  } else if (player.playing) {
    clearInterval(timer)
    player.pause()
    output.textContent = 'UNVERIFIED: a source started playback; check the live search response separately.'
  } else if (Date.now() - started > 15000) {
    clearInterval(timer)
    output.textContent = 'UNVERIFIED: timed out waiting for the player.'
  }
}, 100)
