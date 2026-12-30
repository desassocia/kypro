# KYPRO

Rede social mobile-first com identidade visual preta e verde neon, misturando feed de fotos e stories no estilo Instagram com descoberta de vídeos curtos no estilo TikTok.

## Prioridade atual: seguidores e mensagens

- Seguir e deixar de seguir perfis.
- Contas públicas aceitam seguidores automaticamente.
- Contas privadas recebem solicitações que o dono pode aprovar ou recusar.
- Conversas privadas entre duas contas.\n- Feed híbrido: publicações, stories e área de vídeos curtos.
- Mensagens de texto, histórico por conversa e horário da última atividade.
- Bloqueio de usuários.
- Controles de privacidade de perfil e de quem pode iniciar conversas.
- Selo de verificação reservado à administração.

## Arquivos

- `index.html`: interface inicial e prévia visual do feed, seguidores e Direct.
- `supabase/schema.sql`: tabelas de perfis, seguidores, publicações e políticas RLS iniciais.
- `supabase/messaging.sql`: conversas, mensagens, bloqueios, regras de acesso e aceite automático de seguidores de contas públicas.

## Configurar o backend

1. Crie um projeto no Supabase.
2. No SQL Editor, execute primeiro `supabase/schema.sql`.
3. Depois execute `supabase/messaging.sql`.
4. Em Authentication, habilite cadastro por e-mail e configure a confirmação de e-mail.
5. Em Database > Publications/Realtime, habilite Realtime para a tabela `messages` se quiser receber novas mensagens ao vivo.
6. Conecte o frontend ao projeto usando a URL e a chave publishable (anon).
7. Nunca coloque a chave `service_role`, senha do banco ou qualquer segredo no navegador.

## Estado real do projeto

A interface Direct adicionada neste commit é uma prévia local: as mensagens digitadas nela não são enviadas para outros usuários nem ficam sincronizadas entre dispositivos. O banco já tem a estrutura inicial e políticas de acesso para conversas, mensagens e bloqueios, mas o frontend ainda precisa receber autenticação Supabase e consultas em tempo real antes de virar chat funcional.

As políticas SQL ainda precisam ser executadas e testadas em um projeto Supabase com contas separadas. Antes de abrir ao público, valide RLS, fluxo de solicitação/aceite, bloqueio e privacidade. Não use credenciais administrativas no frontend.
