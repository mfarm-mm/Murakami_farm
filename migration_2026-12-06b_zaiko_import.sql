-- ============================================================
-- 在庫管理：既存データの取り込み（2026-12-06）
-- SupabaseのSQL Editorに貼り付けて「Run」を押してください
--
-- 取り込み元：
--   ・Googleスプレッドシート「薬在庫」の「現在庫」シート（56品目、合計数量を在庫数に。置き場所の内訳と備考はメモ欄へ）
--   ・旧アプリ（バーコード在庫アプリ）の商品写真（Drive「在庫/商品登録画像」、ファイル名のバーコード）
--     写真の商品名とシートの薬名を照合して、バーコード・写真を付けた（19品目）
--     シートに無い品目（22品目）は在庫数0・「未確認」のメモ付きで登録
--   写真はDriveの画像をそのまま表示（Driveのファイルを消すと表示されなくなる）
--
-- 同じバーコード、または同じ名前の品目がすでにある場合は登録しない（2回実行しても重複しない）
-- 登録した品目は「記録」に「登録」（担当：データ移行）として残る
-- ============================================================

with src (barcode, name, category, unit, quantity, image_url, note) as (
  values
  ('4580682370531', 'SGシーサー 500ml', '忌避剤', '本', 1, 'https://drive.google.com/thumbnail?id=1mydzqsHBFiof4Tik0zoUt_GbhdYgYolW&sz=w640', '置き場所：下の薬小屋1'),
  (null, 'ジマンダイセン水和剤 500g', '殺菌剤', '袋', 17, null, '置き場所：古小屋17'),
  ('4961010477236', 'ゲッター水和剤 500g', '殺菌剤', '袋', 1, 'https://drive.google.com/thumbnail?id=1gZt-PYJukhKtT9vUg53kQ0KoA5OBnkEA&sz=w640', '置き場所：古小屋1'),
  (null, 'シグナムWDG 333g', '殺菌剤', '袋', 1, null, '置き場所：古小屋1'),
  (null, 'トップジン 500g', '殺菌剤', '袋', 6, null, '置き場所：古小屋5／下の薬小屋1'),
  (null, 'ベルクート 500g', '殺菌剤', '袋', 1, null, '置き場所：古小屋1'),
  (null, 'ダコニール 500ml', '殺菌剤', '本', 22, null, '置き場所：古小屋22'),
  ('4543887006810', 'フォリオゴールド 500ml', '殺菌剤', '本', 1, 'https://drive.google.com/thumbnail?id=1_vsO85ks_VVlQ6GNXwqZyRwJy4c64eMM&sz=w640', '置き場所：古小屋1'),
  (null, 'ロブラール 500g', '殺菌剤', '袋', 0, null, ''),
  (null, 'スミレックス 100g', '殺菌剤', '袋', 4, null, '置き場所：下の薬小屋4'),
  (null, 'ランマン 500ml', '殺菌剤', '本', 8, null, '置き場所：古小屋7／下の薬小屋1'),
  (null, 'ユニフォーム 3kg', '殺菌剤', '袋', 1, null, '置き場所：倉庫1'),
  (null, 'モスピラン顆粒水溶剤 100g', '殺虫剤', '袋', 6, null, '置き場所：古小屋6'),
  (null, 'ウララDF 250g', '殺虫剤', '袋', 4, null, '置き場所：古小屋2／下の薬小屋2'),
  (null, 'アルバリン顆粒水溶剤 500g', '殺虫剤', '袋', 17, null, '置き場所：古小屋17'),
  (null, 'モベント 1L', '殺虫剤', '本', 0, null, ''),
  (null, 'モベント 250ml', '殺虫剤', '本', 2, null, '置き場所：古小屋2'),
  (null, 'マブリック 250g', '殺虫剤', '袋', 3, null, '置き場所：古小屋3'),
  (null, 'ダニサラバ 500ml', '殺虫剤', '本', 4, null, '置き場所：古小屋4'),
  ('4961010570555', 'コテツフロアブル 500ml', '殺虫剤', '本', 5, 'https://drive.google.com/thumbnail?id=1vUXwaksjRhp4IcU6GZHvD6MvZSv6Uu1A&sz=w640', '置き場所：古小屋3／下の薬小屋2'),
  (null, 'ダイアジノン 3kg', '殺虫剤', '袋', 5, null, '置き場所：古小屋5'),
  (null, 'アグロスリン 500ml', '殺虫剤', '本', 1, null, '置き場所：古小屋1'),
  ('4970856563102', 'ハチハチ乳剤 500ml', '殺虫剤', '本', 4, 'https://drive.google.com/thumbnail?id=1sP54owoL8eGZ1GDLOPIgAZ0oPicNYm8K&sz=w640', '置き場所：古小屋4'),
  ('4909246303301', 'パダンSG水溶剤 500g', '殺虫剤', '袋', 3, 'https://drive.google.com/thumbnail?id=1KAGVISxiXhI_WJFr38wZ-C6xKwSpcxIW&sz=w640', '置き場所：古小屋3'),
  ('4975778122208', 'アクセルフロアブル 500ml', '殺虫剤', '本', 4, 'https://drive.google.com/thumbnail?id=193CxHv_36IQdWNuPMDcXvsSs2_55I-X1&sz=w640', '置き場所：古小屋4'),
  (null, 'サンマイトフロアブル 500ml', '殺虫剤', '本', 1, null, '置き場所：古小屋1'),
  ('4909246303882', 'ダントツ粒剤 3kg', '殺虫剤', '袋', 1, 'https://drive.google.com/thumbnail?id=1jEBXqsJe1gktRMDrgh2tTquKh1KUGzgr&sz=w640', '置き場所：古小屋1'),
  ('4543887102031', 'アファーム乳剤 500ml', '殺虫剤', '本', 4, 'https://drive.google.com/thumbnail?id=1zy6kFRbHoHgq0m8YCDO38OuwETEjDbfW&sz=w640', '置き場所：下の薬小屋4'),
  ('4543887200225', 'アクタラ顆粒水溶剤 100g', '殺虫剤', '本', 1, 'https://drive.google.com/thumbnail?id=1d-zIHIpPwEB1_124tq_zUv18ZSaC6sw0&sz=w640', '置き場所：下の薬小屋1'),
  (null, 'チェス 100g', '殺虫剤', '袋', 10, null, '置き場所：古小屋10'),
  (null, 'コルト 100g', '殺虫剤', '袋', 1, null, '置き場所：下の薬小屋1'),
  (null, 'モスピラン顆粒水溶剤 250g', '殺虫剤', '袋', 18, null, '置き場所：古小屋18'),
  ('4530868011512', 'スピノエース顆粒水和剤 100g', '殺虫剤', '本', 1, 'https://drive.google.com/thumbnail?id=1n8iSwys14g_o1olYyTzwG_TcbIwt8Wno&sz=w640', '置き場所：下の薬小屋1'),
  (null, 'フォース 3kg', '殺虫剤', '袋', 15, null, '置き場所：冷蔵庫前15'),
  (null, 'モレスタン 100g', '殺虫剤・殺菌剤', '袋', 2, null, '置き場所：下の薬小屋2'),
  ('4545007001101', 'ロロックス 300g', '除草剤', '袋', 5, 'https://drive.google.com/thumbnail?id=14yLYV5rGPVNlZg7K3m_Ew_viUf1oJmY_&sz=w640', '置き場所：古小屋5'),
  ('4957919632715', 'ラッソー乳剤 500ml', '除草剤', '本', 53, 'https://drive.google.com/thumbnail?id=1mpLwGYfXHkuZMfehVH3Yi9UZ_VISYHFB&sz=w640', '置き場所：古小屋24／下の薬小屋29'),
  ('4957919633279', 'ポルトフロアブル 500ml', '除草剤', '本', 2, 'https://drive.google.com/thumbnail?id=1ycYUBs0NQCq6MaZzoNmPLuquLzRTHsh7&sz=w640', '置き場所：古小屋2'),
  ('4961010434840', 'ナブ乳剤 500ml', '除草剤', '本', 7, 'https://drive.google.com/thumbnail?id=16FTOgL87fCDqaXLOD-Y445Cue-9rQygn&sz=w640', '置き場所：古小屋7'),
  ('4957919636072', 'トレファノサイド乳剤 500ml', '除草剤', '本', 0, 'https://drive.google.com/thumbnail?id=1p6CbfyYz4glGf11P2yx39C_ZsWo6m2I1&sz=w640', ''),
  (null, 'プリグロックス 1L', '除草剤', '本', 2, null, '置き場所：下の薬小屋2　2025.10に期限切れ'),
  (null, 'グリホアップ 500ml', '除草剤', '本', 3, null, '置き場所：古小屋3　期限切れ'),
  ('4545007001569', 'ドライバー 500ml', '展着剤', '本', 0, 'https://drive.google.com/thumbnail?id=1W3M1iJah6kaHStkRwfIZLAr4H1-DsYm5&sz=w640', ''),
  (null, 'スカッシュ', '展着剤', '個', 0, null, ''),
  ('4536966161128', 'まくぴか 500ml', '展着剤', '本', 1, 'https://drive.google.com/thumbnail?id=1tojM__uWpfRP5KhkPgPy9KY0T4uep0C4&sz=w640', '置き場所：下の薬小屋1'),
  (null, '沼尻栄養剤', '肥料', '個', 0, null, ''),
  ('4907864009131', 'アンビションG2 1L', '肥料', '本', 7, 'https://drive.google.com/thumbnail?id=1fjh-6Pq-7aQygug_sz9cgb2RrCoHDpLU&sz=w640', '置き場所：古小屋7'),
  (null, 'ストラクチャー 10L', '肥料', '本', 3, null, '置き場所：古小屋1／倉庫2'),
  (null, '酵素', '肥料', '個', 0, null, ''),
  (null, 'パワー液肥', '肥料', '個', 0, null, ''),
  (null, 'カルタス 10kg', '肥料', '袋', 1, null, '置き場所：下の薬小屋1'),
  (null, 'りゅうあん 20kg', '肥料', '袋', 1, null, '置き場所：下の薬小屋1'),
  (null, 'PHダウン剤 20kg', '肥料', '袋', 1, null, '置き場所：下の薬小屋1'),
  (null, 'グルタン', '肥料', '個', 1, null, '置き場所：下の薬小屋1'),
  (null, 'アミハート 20kg', '肥料', '袋', 2, null, '置き場所：倉庫2'),
  (null, 'FTE 2kg', '肥料', '袋', 20, null, '置き場所：冷蔵庫前20'),
  ('4531607001405', 'ゴーゴーサン乳剤 500ml', '除草剤', '本', 0, 'https://drive.google.com/thumbnail?id=1NpePRghhTPr3Vo4hd9ZkIG27UauWtpil&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4543887300215', 'アミスター20フロアブル 250ml', '殺菌剤', '本', 0, 'https://drive.google.com/thumbnail?id=1EPUxmS_S_jVE_S5n32gtx8ssdOFfH1V6&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4543887404524', 'スコア顆粒水和剤 335g', '殺菌剤', '袋', 0, 'https://drive.google.com/thumbnail?id=1RhMmuMAsxv6X9E8v8DsSVMHqET7CxxWQ&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4545007001590', 'ベネビアOD 500ml', '殺虫剤', '本', 0, 'https://drive.google.com/thumbnail?id=1PYwM89QFjuKao0YGI_jKHvSwdVoiWrYI&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4562162591414', 'セレクト乳剤 500ml', '除草剤', '本', 0, 'https://drive.google.com/thumbnail?id=1BIbiHD0Ksn8HKInC85egZYekXZgzTNRT&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4580146532376', 'ベジセイバー 500ml', '殺菌剤', '本', 0, 'https://drive.google.com/thumbnail?id=1F39NNppfY0mZJWzIYpGuk12mLL-i-xnw&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4580682370302', 'Sa-Amino（エスエーアミノ） 1L', '肥料', '本', 0, 'https://drive.google.com/thumbnail?id=11ORjdu-KjDB_xyY-q4mD0YJ3tvUumNbi&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4580682370517', 'SG-Prime（エスジープライム） 1L', '肥料', '本', 0, 'https://drive.google.com/thumbnail?id=1Xp4v6CulQ7I3_4n-mLTyNBx9peXJrNir&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4582163104482', 'シン・ウィード 500ml', '肥料', '本', 0, 'https://drive.google.com/thumbnail?id=16lPSZzmxzLVnjg2UdSQe6ID7pl2QAmu7&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4589858870417', 'プレバソンフロアブル5 500ml', '殺虫剤', '本', 0, 'https://drive.google.com/thumbnail?id=16TtofSLFJSDcg6Yp_iTTSUWFOZ4BjzOE&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4907864009148', 'アンビション アルガ 1L', '肥料', '本', 0, 'https://drive.google.com/thumbnail?id=1MBGumr6qZR8xfaEg632qOPdFovYGdYjJ&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4909246301598', 'クリマートU粒剤', '除草剤', '個', 0, 'https://drive.google.com/thumbnail?id=1UjXZRq2c2_6akheZoQiNUYlGk1hKUTWo&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4909246302915', 'プレオフロアブル 500ml', '殺虫剤', '本', 0, 'https://drive.google.com/thumbnail?id=1ytFc7j4AaAalOG1WY0gOH_zygnslUAzC&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4909246306043', 'ディアナSC 100ml', '殺虫剤', '本', 0, 'https://drive.google.com/thumbnail?id=1LBbxNSkeX8ROww0Mj0Zr9svGxyDWnvIV&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4957919633293', 'ポルトフロアブル 2.5L', '除草剤', '本', 0, 'https://drive.google.com/thumbnail?id=1FCs5YG5xukPFVwdCIEu-qH_1ZOJjqz3z&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4961010477212', 'ゲッター水和剤 100g', '殺菌剤', '袋', 0, 'https://drive.google.com/thumbnail?id=1Xve8blYkEA2UHM4K3Jx3OskDxBZVD8b3&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4975778124639', 'バサグラン液剤 500ml', '除草剤', '本', 0, 'https://drive.google.com/thumbnail?id=1ICJKTkwhrNbBWxd9eH7qqsfYSgFeDFUH&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('4975778225909', 'ロロックス（日本農薬） 300g', '除草剤', '袋', 0, 'https://drive.google.com/thumbnail?id=1Dk98IfwfGEYE5vqF-PGGFDezt8a_lXVf&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('8436583074213', 'サンガード 1L', '肥料', '本', 0, 'https://drive.google.com/thumbnail?id=1Ss7oD5Ii_4Chd7jxwC_A0geWqIXw4TQw&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('8436583074237', 'ヒートガード 1L', '肥料', '本', 0, 'https://drive.google.com/thumbnail?id=1QkV9qT4Ul9Ou5_eZP1sB3xK5pBd9IXmY&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('8437019156619', 'テカミンマックス', '肥料', '個', 0, 'https://drive.google.com/thumbnail?id=1nMD20268vT9PBYrk-0IpJSCO4K5FVVyG&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください'),
  ('8437019156688', 'テカミンフラワー 1.2kg', '肥料', '袋', 0, 'https://drive.google.com/thumbnail?id=1cJQ8ZfMkBVdJc3y90sOgSNGR5Fr4s-Ab&sz=w640', '在庫数は未確認（旧アプリの写真から登録）。数えて「修正」で入れてください')
),
ins as (
  insert into public.zaiko_items (barcode, name, category, unit, quantity, min_qty, image_url, note, updated_by)
  select s.barcode, s.name, s.category, s.unit, s.quantity, 1, s.image_url, s.note, 'データ移行'
  from src s
  where not exists (
    select 1 from public.zaiko_items z
    where (s.barcode is not null and z.barcode = s.barcode) or z.name = s.name
  )
  returning id, name, barcode, category, unit, quantity
)
insert into public.zaiko_history (item_id, item_name, barcode, category, unit, op_type, change_qty, after_qty, staff_name)
select id, name, barcode, category, unit, '登録', quantity, quantity, 'データ移行'
from ins;

-- 確認：登録された品目数
select count(*) as "品目数" from public.zaiko_items;

-- ============================================================
-- 完了！
-- ============================================================
