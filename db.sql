-- ============================================
-- PASSO 1: Habilitar a extensão pgvector
-- ============================================
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ============================================
-- PASSO 2: Criar tabela principal de documentos
-- ============================================
CREATE TABLE IF NOT EXISTS documents (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  content TEXT NOT NULL,
  metadata JSONB DEFAULT '{}',
  embedding VECTOR(1536),
  created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW(),
  updated_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- ============================================
-- PASSO 3: Criar índices para performance
-- ============================================

-- Índice para busca vetorial por similaridade (cosine)
CREATE INDEX IF NOT EXISTS idx_documents_embedding
ON documents
USING hnsw (embedding vector_cosine_ops)
WITH (m = 16, ef_construction = 64);

-- Índice para filtros por metadata
CREATE INDEX IF NOT EXISTS idx_documents_metadata
ON documents
USING gin (metadata);

-- Índice para busca por data
CREATE INDEX IF NOT EXISTS idx_documents_created_at
ON documents (created_at DESC);

-- ============================================
-- PASSO 4: Função de busca por similaridade
-- (OBRIGATÓRIA para o n8n funcionar com Supabase)
-- ============================================
CREATE OR REPLACE FUNCTION match_documents(
  query_embedding VECTOR(1536),
  match_count INT DEFAULT 10,
  filter JSONB DEFAULT '{}'
)
RETURNS TABLE (
  id UUID,
  content TEXT,
  metadata JSONB,
  similarity FLOAT
)
LANGUAGE plpgsql
AS 
$$
BEGIN
  RETURN QUERY
  SELECT
    d.id,
    d.content,
    d.metadata,
    (1 - (d.embedding <=> query_embedding))::FLOAT AS similarity
  FROM documents d
  WHERE
    CASE
      WHEN filter = '{}'::JSONB THEN TRUE
      ELSE d.metadata @> filter
    END
  ORDER BY d.embedding <=> query_embedding
  LIMIT match_count;
END;
$$
;

-- ============================================
-- PASSO 5: Função de busca COM threshold mínimo
-- ============================================
CREATE OR REPLACE FUNCTION match_documents_with_score(
  query_embedding VECTOR(1536),
  match_count INT DEFAULT 10,
  min_similarity FLOAT DEFAULT 0.70,
  filter JSONB DEFAULT '{}'
)
RETURNS TABLE (
  id UUID,
  content TEXT,
  metadata JSONB,
  similarity FLOAT
)
LANGUAGE plpgsql
AS 
$$
BEGIN
  RETURN QUERY
  SELECT
    d.id,
    d.content,
    d.metadata,
    (1 - (d.embedding <=> query_embedding))::FLOAT AS similarity
  FROM documents d
  WHERE
    (1 - (d.embedding <=> query_embedding))::FLOAT >= min_similarity
    AND CASE
      WHEN filter = '{}'::JSONB THEN TRUE
      ELSE d.metadata @> filter
    END
  ORDER BY d.embedding <=> query_embedding
  LIMIT match_count;
END;
$$
;

-- ============================================
-- PASSO 6: Função para atualizar timestamp
-- ============================================
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS 
$$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$
 LANGUAGE plpgsql;

CREATE TRIGGER trigger_update_documents_timestamp
BEFORE UPDATE ON documents
FOR EACH ROW
EXECUTE FUNCTION update_updated_at();

-- ============================================
-- PASSO 7: Tabela de controle de uploads
-- (para rastrear documentos enviados)
-- ============================================
CREATE TABLE IF NOT EXISTS upload_logs (
  id UUID DEFAULT uuid_generate_v4() PRIMARY KEY,
  file_name TEXT,
  file_type TEXT,
  category TEXT DEFAULT 'geral',
  chunks_count INT DEFAULT 0,
  status TEXT DEFAULT 'processing',
  error_message TEXT,
  created_at TIMESTAMP WITH TIME ZONE DEFAULT NOW()
);

-- ============================================
-- PASSO 8: View útil para consultas rápidas
-- ============================================
CREATE OR REPLACE VIEW v_documents_summary AS
SELECT
  metadata->>'source' AS fonte,
  metadata->>'category' AS categoria,
  COUNT(*) AS total_chunks,
  MIN(created_at) AS primeiro_upload,
  MAX(created_at) AS ultimo_upload
FROM documents
GROUP BY metadata->>'source', metadata->>'category'
ORDER BY MAX(created_at) DESC;

-- ============================================
-- VERIFICAÇÃO: Confirmar que tudo foi criado
-- ============================================
SELECT
  'documents' AS tabela,
  COUNT(*) AS registros
FROM documents
UNION ALL
SELECT
  'upload_logs' AS tabela,
  COUNT(*) AS registros
FROM upload_logs;



-- Rodar após executar o script acima
SELECT * FROM v_documents_summary;

-- Testar se a função match_documents existe
SELECT proname, proargtypes
FROM pg_proc
WHERE proname = 'match_documents';





Executar depois
------------------------------------------------------------------------------------------
-- ============================================
-- 1. VERIFICAR SE A EXTENSÃO VECTOR EXISTE
-- ============================================
CREATE EXTENSION IF NOT EXISTS vector;

-- ============================================
-- 2. VERIFICAR/CRIAR ÍNDICES DE PERFORMANCE
-- ============================================

-- Índice para busca vetorial por similaridade
DROP INDEX IF EXISTS idx_documents_embedding;
CREATE INDEX idx_documents_embedding
ON documents
USING hnsw (embedding vector_cosine_ops)
WITH (m = 16, ef_construction = 64);

-- Índice para filtros por metadata
DROP INDEX IF EXISTS idx_documents_metadata;
CREATE INDEX idx_documents_metadata
ON documents
USING gin (metadata);

-- Índice por data
DROP INDEX IF EXISTS idx_documents_created_at;
CREATE INDEX idx_documents_created_at
ON documents (created_at DESC);

-- ============================================
-- 3. RECRIAR A FUNÇÃO match_documents
--    (ESSENCIAL para o n8n Supabase Vector Store)
-- ============================================
DROP FUNCTION IF EXISTS match_documents;

CREATE OR REPLACE FUNCTION match_documents(
  query_embedding VECTOR(1536),
  match_count INT DEFAULT 10,
  filter JSONB DEFAULT '{}'
)
RETURNS TABLE (
  id UUID,
  content TEXT,
  metadata JSONB,
  similarity FLOAT
)
LANGUAGE plpgsql
AS 
$$
BEGIN
  RETURN QUERY
  SELECT
    d.id,
    d.content,
    d.metadata,
    (1 - (d.embedding <=> query_embedding))::FLOAT AS similarity
  FROM documents d
  WHERE
    CASE
      WHEN filter = '{}'::JSONB THEN TRUE
      ELSE d.metadata @> filter
    END
  ORDER BY d.embedding <=> query_embedding
  LIMIT match_count;
END;
$$
;

-- ============================================
-- 4. TRIGGER PARA ATUALIZAR updated_at
-- ============================================
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS 
$$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$
 LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trigger_update_documents_timestamp ON documents;
CREATE TRIGGER trigger_update_documents_timestamp
BEFORE UPDATE ON documents
FOR EACH ROW
EXECUTE FUNCTION update_updated_at();

-- ============================================
-- 5. VIEW PARA MONITORAMENTO
-- ============================================
CREATE OR REPLACE VIEW v_documents_summary AS
SELECT
  metadata->>'source' AS fonte,
  metadata->>'category' AS categoria,
  COUNT(*) AS total_chunks,
  MIN(created_at) AS primeiro_upload,
  MAX(created_at) AS ultimo_upload
FROM documents
GROUP BY metadata->>'source', metadata->>'category'
ORDER BY MAX(created_at) DESC;

-- ============================================
-- 6. VERIFICAÇÃO FINAL
-- ============================================

-- Verificar tabela
SELECT column_name, data_type
FROM information_schema.columns
WHERE table_name = 'documents'
ORDER BY ordinal_position;

-- Verificar função
SELECT proname FROM pg_proc WHERE proname = 'match_documents';

-- Verificar índices
SELECT indexname FROM pg_indexes WHERE tablename = 'documents';

-- Contar registros
SELECT COUNT(*) AS total_documentos FROM documents;
