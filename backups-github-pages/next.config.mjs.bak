const repo = 'SITE-V4'

/**
 * GITHUB_PAGES=true → sous-chemin /SITE-V4 (elitoh94340.github.io/SITE-V4/)
 * GITHUB_PAGES_CUSTOM_DOMAIN=true → racine (doublagetournezbobines.fr)
 * sinon → racine (build local / IONOS)
 */
const isProjectSubpath =
  process.env.GITHUB_PAGES === 'true' &&
  process.env.GITHUB_PAGES_CUSTOM_DOMAIN !== 'true'
const basePath = isProjectSubpath ? `/${repo}` : ''

/** @type {import('next').NextConfig} */
const nextConfig = {
  output: 'export',
  trailingSlash: true,

  basePath: basePath || undefined,
  assetPrefix: basePath || undefined,

  images: {
    unoptimized: true,
  },

  typescript: {
    ignoreBuildErrors: true,
  },

  env: {
    NEXT_PUBLIC_BASE_PATH: basePath,
  },
}

export default nextConfig