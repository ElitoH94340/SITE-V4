'use client'

import { useEffect, useState } from 'react'

import { withBasePath } from '@/lib/paths'

/** Charge la source vidéo uniquement lorsque l’élément entre dans le viewport. */
export function useDeferredVideoSrc(
  path: string,
  elementRef: React.RefObject<HTMLVideoElement | null>,
  enabled = true,
) {
  const [src, setSrc] = useState<string | undefined>(undefined)

  useEffect(() => {
    if (!enabled) return
    const node = elementRef.current
    if (!node) return

    const observer = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return
        setSrc(withBasePath(path))
        observer.disconnect()
      },
      { rootMargin: '80px', threshold: 0.15 },
    )

    observer.observe(node)
    return () => observer.disconnect()
  }, [path, elementRef, enabled])

  return src
}