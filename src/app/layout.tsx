import './globals.css';
import type { Metadata } from 'next';
import { siteUrl } from '@/lib/siteUrl';
import PreviewDbWarning from '@/components/PreviewDbWarning';

export const metadata: Metadata = {
  // OGP・canonical・相対画像パスの基準URL（NEXT_PUBLIC_SITE_URL があればそれ、無ければVercel/既定）
  metadataBase: new URL(siteUrl()),
  title: 'Miri — みんなのプロフィール帳SNS',
  description: '平成プロフィール帳 × シール帳 × SNS。お題に答えて、プロフ帳を交換しよう。',
  icons: {
    icon: '/icon.png',
    apple: '/icon.png',
  },
  openGraph: {
    title: 'Miri — みんなのプロフィール帳SNS',
    description: '平成プロフィール帳 × シール帳 × SNS。お題に答えて、プロフ帳を交換しよう。',
    images: ['/icon.png'],
    type: 'website',
  },
  twitter: {
    card: 'summary',
    title: 'Miri — みんなのプロフィール帳SNS',
    description: '平成プロフィール帳 × シール帳 × SNS。お題に答えて、プロフ帳を交換しよう。',
    images: ['/icon.png'],
  },
  manifest: '/manifest.json',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ja">
      <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <meta name="theme-color" content="#4F73E8" />
        <meta name="apple-mobile-web-app-capable" content="yes" />
        <meta name="apple-mobile-web-app-status-bar-style" content="default" />
        <meta name="apple-mobile-web-app-title" content="Miri" />
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link rel="preconnect" href="https://fonts.gstatic.com" crossOrigin="anonymous" />
        <link
          href="https://fonts.googleapis.com/css2?family=Caveat:wght@400;700&family=DotGothic16&family=Gaegu:wght@400;700&family=Hachi+Maru+Pop&family=Kosugi+Maru&family=Mochiy+Pop+One&family=Kalam:wght@400;700&family=Klee+One:wght@400;600&family=M+PLUS+Rounded+1c:wght@400;700;800&family=Ma+Shan+Zheng&family=Sriracha&family=Yomogi&family=Yusei+Magic&family=Zen+Kurenaido&display=swap"
          rel="stylesheet"
        />
      </head>
      <body>
        {/* 検証用のデータベースにつないだプレビューだけに出す目印（本番の取り違えを防ぐ）。操作のじゃまにならないよう、クリックは下に通す */}
        {process.env.NEXT_PUBLIC_DB_LABEL === 'staging' && (
          <div aria-hidden className="pointer-events-none fixed left-1/2 top-1 z-[200] -translate-x-1/2 rounded-full bg-amber-900/85 px-3 py-0.5 text-[11px] font-black text-white">
            検証環境（検証用データベース）
          </div>
        )}
        {/* プレビューで接続先を確かめられないときだけ、赤い警告を出す（本番では何も出さない） */}
        <PreviewDbWarning />
        {children}
      </body>
    </html>
  );
}
