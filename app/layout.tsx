import { Analytics } from '@vercel/analytics/next'
import type { Metadata, Viewport } from 'next'
import { Instrument_Serif, Geist } from 'next/font/google'
import { SiteHeader } from '@/components/site-header'
import { SiteFooter } from '@/components/site-footer'
import { withBasePath } from '@/lib/paths'
import './globals.css'

const FAVICON = withBasePath('/tournez bobines logo 3.png')

const geist = Geist({
  subsets: ['latin'],
  variable: '--font-geist',
})

const instrumentSerif = Instrument_Serif({
  subsets: ['latin'],
  weight: '400',
  variable: '--font-instrument-serif',
})

export const metadata: Metadata = {
  title: {
    default: 'Tournez Bobines — Le doublage pour tous',
    template: '%s — Tournez Bobines',
  },
  description: 'Le doublage pour tous. Studio, événements et savoir-faire.',
  icons: {
    icon: [
      {
        url: FAVICON,
        type: 'image/png',
      },
    ],
    apple: FAVICON,
  },
}

export const viewport: Viewport = {
  colorScheme: 'light dark',
  themeColor: [
    { media: '(prefers-color-scheme: light)', color: 'white' },
    { media: '(prefers-color-scheme: dark)', color: 'black' },
  ],
}

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode
}>) {
  return (
    <html lang="fr" className={`bg-neutral-950 ${geist.variable} ${instrumentSerif.variable}`}>
      <body className="bg-neutral-950 font-sans antialiased text-neutral-50">
        <SiteHeader />
        <main>{children}</main>
        <SiteFooter />
        {process.env.NODE_ENV === 'production' && <Analytics />}
      </body>
    </html>
  )
}
