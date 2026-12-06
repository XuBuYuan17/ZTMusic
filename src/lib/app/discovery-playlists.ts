import daily from '../../assets/discovery/daily.svg'
import heart from '../../assets/discovery/heart.svg'
import roaming from '../../assets/discovery/roaming.svg'
import radar from '../../assets/discovery/radar.svg'

export const discoveryPlaylists = [
  { key: 'daily', routeId: -1, name: '每日推荐', coverImgUrl: daily, description: '每天更新' },
  { key: 'heart', routeId: -2, name: '心动模式', coverImgUrl: heart, description: '从喜欢的歌出发' },
  { key: 'roaming', routeId: -3, name: '漫游模式', coverImgUrl: roaming, description: '漫游发现新歌' },
  { key: 'radar', routeId: -4, name: '私人雷达', coverImgUrl: radar, description: '按口味推荐' },
] as const
export type DiscoveryPlaylistKey = typeof discoveryPlaylists[number]['key']
