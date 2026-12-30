# KYPRO

Rede social com identidade visual preta e verde neon.

## Recursos planejados
- Perfis, selo de verificação administrado pela equipe e biografia.
- Seguidores, seguindo e solicitações para contas privadas.
- Publicações, curtidas e comentários.
- Preferências de privacidade: conta privada, listas de seguidores/seguindo ocultas, publicações e stories limitados a seguidores e mensagens restritas.
- Interface responsiva para celular e desktop.

## Estrutura
- `index.html`: primeira interface navegável (prévia local).
- `supabase/schema.sql`: estrutura inicial do banco e políticas de Row Level Security.

## Configuração do backend
1. Crie um projeto Supabase.
2. Abra SQL Editor e execute `supabase/schema.sql`.
3. Configure Supabase Auth (confirmação de e-mail e recuperação de conta).
4. Conecte o frontend usando a URL do projeto e a chave publishable.
5. Nunca coloque a chave `service_role` ou qualquer segredo no navegador.

## Estado atual
A interface é uma prévia e ainda não autentica nem sincroniza usuários. As configurações visuais de privacidade ainda não alteram permissões reais até a conexão com Supabase. Antes de publicar, teste as políticas RLS com contas de teste diferentes e revise as regras de seguidores, conteúdo e armazenamento.
