'use client';

// プレビューで、つながった DB が検証用だと確かめられないときに出す警告（本番・開発では何も出さない）
// このときアプリは、DB の読み書き・ログインを止めている（src/lib/dbGuard.ts）。
import { useEffect, useState } from 'react';
import { isPreviewDeploy, previewDbStatus, type PreviewDbStatus } from '@/lib/dbGuard';

export default function PreviewDbWarning() {
  const [status, setStatus] = useState<PreviewDbStatus | null>(null);
  useEffect(() => {
    if (!isPreviewDeploy()) return;
    let alive = true;
    previewDbStatus().then((s) => { if (alive) setStatus(s); }).catch(() => {});
    return () => { alive = false; };
  }, []);
  if (status !== 'not_staging' && status !== 'unreachable') return null;
  return (
    <div role="alert" data-preview-db-warning={status} className="fixed inset-x-0 top-0 z-[210] bg-red-700 px-4 py-2 text-center text-xs font-black leading-5 text-white">
      {status === 'not_staging'
        ? '⚠️ このプレビューは、検証用のデータベースにつながっていることを確認できません（本番の可能性）。安全のため、ログイン・読み書きを止めています。'
        : '⚠️ データベースに届かないため、ログイン・読み書きを止めています。しばらくしてから再読みこみしてください。'}
    </div>
  );
}
