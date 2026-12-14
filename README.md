# Tazo Music · Garmin Forerunner 165 / 165 Music

MVP v0.3 de controle remoto pessoal do Spotify, com interface AMOLED 390×390, capa quadrada, título, artista, progresso, controles físicos e tela de volume. O áudio continua no iPhone ou dispositivo Spotify Connect ativo. Não faz streaming no relógio.

## Cabeçalho do player (v0.3)

Hora local em 24h, dia da semana e data, frequência cardíaca do sensor do relógio (eventos de 1 Hz enquanto o player está visível) e temperatura externa em °C obtida do cache de clima Garmin. A temperatura não é uma leitura de termômetro interno e depende da sincronização do Garmin Connect. Sem dados disponíveis, a interface mostra `--`. Não envia frequência cardíaca ou clima ao Worker; esses dados ficam no relógio. O sensor é desativado quando a tela é fechada. Teste de compilação e hardware pendentes.

## Teste demo

1. Instale o [Connect IQ SDK Manager](https://developer.garmin.com/connect-iq/sdk/) e a extensão [Monkey C](https://marketplace.visualstudio.com/items?itemName=garmin.monkey-c) no VS Code.
2. Abra a pasta garmin, instale os dispositivos fr165/fr165m no SDK Manager e gere uma chave de desenvolvedor com Monkey C: Generate a Developer Key.
3. Copie garmin/Config.mc.example para garmin/source/Config.mc. Com os valores vazios, o aplicativo abre em modo demo.
4. Pressione F5 para simular. Use Monkey C: Build for Device e copie o PRG para GARMIN/APPS via USB.

UP: anterior; DOWN: próxima; START: play/pause; BACK: sair. Toque em VOLUME para abrir a tela dedicada: UP/DOWN ou +/− alteram 5 pontos percentuais; START/BACK volta ao player. O demo não reproduz áudio. O gesto MENU e os controles físicos ainda precisam ser testados. O volume real depende de supports_volume na API Spotify; iPhone e fones Bluetooth podem não aceitar o comando.

## Spotify

Crie um aplicativo no [Spotify Developer Dashboard](https://developer.spotify.com/dashboard). Redirect URI exata: http://127.0.0.1:8888/callback. Selecione Web API, se a opção aparecer. Requer conta Premium e acesso autorizado ao app.

Na pasta worker, com Node.js 20+ e PowerShell:

    npm install
    $env:SPOTIFY_CLIENT_ID = 'SEU_CLIENT_ID'
    $env:SPOTIFY_CLIENT_SECRET = 'SEU_CLIENT_SECRET'
    npm run auth

Abra o link indicado no terminal e autorize. Guarde o refresh token em segurança. Nunca compartilhe credenciais no chat ou GitHub.

## Cloudflare

Na pasta worker:

    npx wrangler login
    npm run deploy
    npx wrangler secret put SPOTIFY_CLIENT_ID
    npx wrangler secret put SPOTIFY_CLIENT_SECRET
    npx wrangler secret put SPOTIFY_REFRESH_TOKEN
    npx wrangler secret put WATCH_TOKEN

Gere WATCH_TOKEN com node -e "console.log(require('node:crypto').randomBytes(32).toString('hex'))". Configure BASE_URL e WATCH_TOKEN apenas no arquivo local garmin/source/Config.mc. Não distribua o PRG com token embutido. Revogue e rotacione se necessário. As credenciais Spotify ficam nos secrets do Worker. Não há banco de dados nem histórico de músicas. O Worker consulta estado a cada 15 segundos enquanto o app está aberto e após comandos. A capa é carregada quando muda sua URL.

## Validação

Execute npm test na pasta worker. Testes do backend simulam a API e não validam a integração real. Código Monkey C ainda não compilado nem testado em relógio físico. Antes de habilitar a integração real, finalize a atribuição com o logotipo oficial Spotify e verifique conformidade com as [diretrizes de design](https://developer.spotify.com/personal/documentation/design) e [política](https://developer.spotify.com/personal/documentation/policy). Não modificar capas nem utilizar dados Spotify para IA. O aplicativo não substitui o player nativo do Garmin nem funciona como overlay durante treino. Respostas 401/403/429 podem indicar credenciais, permissões ou limites da API.

## Estrutura

- garmin/: interface Monkey C e recursos.
- worker/: proxy Cloudflare, OAuth, estado e comandos Spotify.
- garmin/Config.mc.example: modelo seguro de configuração.
