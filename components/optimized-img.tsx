import { withBasePath } from '@/lib/paths'

type OptimizedImgProps = React.ImgHTMLAttributes<HTMLImageElement> & {
  src: string
  /** Image LCP au-dessus de la ligne de flottaison */
  priority?: boolean
}

export function OptimizedImg({
  src,
  priority = false,
  loading,
  decoding = 'async',
  fetchPriority,
  ...props
}: OptimizedImgProps) {
  return (
    // eslint-disable-next-line @next/next/no-img-element
    <img
      src={withBasePath(src)}
      loading={loading ?? (priority ? 'eager' : 'lazy')}
      decoding={decoding}
      fetchPriority={fetchPriority ?? (priority ? 'high' : 'low')}
      {...props}
    />
  )
}