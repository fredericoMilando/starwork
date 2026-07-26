# StarWork — versão web (ficheiro original + backend real)

Este é literalmente o `StarWork.dc.html` do teu protótipo, ligado a um
backend real em Supabase. Não foi reescrito noutra tecnologia — o motor
de template (`support.js`) e o HTML são os mesmos; só a lógica interna
que antes usava dados falsos (`jobs()`, `candidates()`, `myJobs()`, o
login/OTP simulado) agora chama o Supabase a sério.

**Importante:** por causa de como `support.js` funciona (carrega
React/ReactDOM/Babel de um CDN e recompila o código no browser), isto só
pode ser **Web/PC** — não dá para gerar apps nativas iOS/Android a partir
deste ficheiro. Se precisares de apps nativas, isso teria de ser outro
projecto (posso ajudar quando quiseres).

## Âmbito ligado ao backend (F1 — MVP)

- Splash → Login/Registo → verificação por código (email, 6 dígitos)
- Escolha de papel (Candidato/Empresa)
- Candidato: lista de vagas (pesquisa, filtros, ordenar), detalhe da
  vaga, candidatar-se
- Empresa: criar perfil da empresa, dashboard (vagas + candidatos
  reais), publicar vaga, triagem de candidatos (aceitar/rejeitar/
  entrevistar)

Todos os outros ecrãs do ficheiro (mensagens, avaliações, rastreio GPS,
analytics, definições…) continuam a funcionar como protótipo visual com
dados de exemplo — não foram ligados ao backend nesta fase.

**Campos que existiam no design mas não têm dados reais** (rating de
vagas, "empresa verificada", match % de candidatos, anos de experiência,
bio) foram removidos da interface em vez de mostrar números inventados.

## Como correr

Não tem build nem `npm install` — é HTML servido diretamente. Mas evita
abrir o ficheiro com duplo-clique (`file://`), porque alguns browsers
bloqueiam pedidos de rede a partir de páginas locais. Serve a pasta com
qualquer servidor estático, por exemplo:

```
npx http-server -p 8899
```

Depois abre `http://localhost:8899/StarWork.dc.html`.

## Configuração do Supabase

As credenciais estão em `config.js`:

```js
window.STARWORK_SUPABASE_URL = '...';
window.STARWORK_SUPABASE_ANON_KEY = '...';
```

Usa sempre a **anon key** (é segura para expor — protegida pelas regras
de segurança na base de dados). Nunca ponhas a `service_role key` aqui.

O esquema da base de dados (tabelas, RLS) é o mesmo do projecto Supabase
já criado — não precisa de nenhuma migração nova.
