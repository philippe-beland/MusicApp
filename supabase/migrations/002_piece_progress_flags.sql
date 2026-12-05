-- ============================================================
-- Migration 002 — Add progress flags to piece
-- ============================================================

ALTER TABLE piece
  ADD COLUMN IF NOT EXISTS listened    BOOLEAN DEFAULT false,
  ADD COLUMN IF NOT EXISTS score_read  BOOLEAN DEFAULT false,
  ADD COLUMN IF NOT EXISTS transcribed BOOLEAN DEFAULT false,
  ADD COLUMN IF NOT EXISTS analyzed    BOOLEAN DEFAULT false,
  ADD COLUMN IF NOT EXISTS played      BOOLEAN DEFAULT false;
