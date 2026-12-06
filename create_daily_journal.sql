-- Logboek › Wedstrijd: wedstrijdreflecties (speler vult in, coach leest mee)
-- Run in Supabase → SQL Editor.
CREATE TABLE IF NOT EXISTS daily_journal (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id       uuid REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL DEFAULT auth.uid(),
  entry_date    date NOT NULL,
  type          text NOT NULL DEFAULT 'match' CHECK (type IN ('match', 'training')),
  opponent      text,
  match_score   text,
  mental_score  smallint,
  mood          smallint,
  energy        smallint,
  worked_on     text,
  went_well     text,
  improve       text,
  challenging   text,
  pressure      text,
  takeaway      text,
  created_at    timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS daily_journal_user ON daily_journal (user_id, entry_date DESC);
ALTER TABLE daily_journal ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Own or admin read journal" ON daily_journal;
CREATE POLICY "Own or admin read journal" ON daily_journal FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND is_admin = true));
DROP POLICY IF EXISTS "Own insert journal" ON daily_journal;
CREATE POLICY "Own insert journal" ON daily_journal FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "Own update journal" ON daily_journal;
CREATE POLICY "Own update journal" ON daily_journal FOR UPDATE TO authenticated
  USING (auth.uid() = user_id) WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "Own or admin delete journal" ON daily_journal;
CREATE POLICY "Own or admin delete journal" ON daily_journal FOR DELETE TO authenticated
  USING (auth.uid() = user_id OR EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND is_admin = true));

NOTIFY pgrst, 'reload schema';
select '✓ Klaar' as status;
