-- Profiel: uitslagen van de tennis-persoonlijkheidstest (speler vult in, coach leest mee)
-- Run in Supabase → SQL Editor.
CREATE TABLE IF NOT EXISTS personality_results (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid REFERENCES auth.users(id) ON DELETE CASCADE NOT NULL DEFAULT auth.uid(),
  version     text NOT NULL,
  answers     jsonb NOT NULL,
  scores      jsonb NOT NULL,
  created_at  timestamptz DEFAULT now()
);
CREATE INDEX IF NOT EXISTS personality_results_user ON personality_results (user_id, created_at DESC);
ALTER TABLE personality_results ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Own or admin read profile" ON personality_results;
CREATE POLICY "Own or admin read profile" ON personality_results FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND is_admin = true));
DROP POLICY IF EXISTS "Own insert profile" ON personality_results;
CREATE POLICY "Own insert profile" ON personality_results FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);
DROP POLICY IF EXISTS "Admin delete profile" ON personality_results;
CREATE POLICY "Admin delete profile" ON personality_results FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM profiles WHERE id = auth.uid() AND is_admin = true));

select '✓ Klaar' as status;
