# Revisão de Segurança e Privacidade — Weather Plus

**Data:** 2026-11-29  
**Projeto:** `/home/fgm/devel/weather-plus` — plugin `weather-plus` v1.4.0 para Omarchy/Quickshell  
**Base analisada:** commit `1006d1f` com as mudanças pendentes no working tree, incluindo o radar global, o painel com braille embutido, o renderer Rust auxiliar e o posicionamento da janela tmaps.  
**Método:** revisão estática do código-fonte e testes, complementada por auditorias independentes (fluxos de privacidade e controles de segurança). Não houve pentest dinâmico nem análise de binários de shader (`qsb` não está instalado; 3 testes são pulados por esse motivo). Dos 139 testes definidos, 136 passam e 3 são pulados; `scripts/lint` reporta apenas os 2 avisos pré-existentes.

---

## 1. Resumo executivo

| Área | Resultado | Severidade máxima |
| --- | --- | --- |
| Injeção de comando / opções de curl / notificações | Nenhum caminho explorável encontrado | **Info** |
| SSRF / allowlist de hosts | Nenhum bypass encontrado | **Info** |
| Path traversal / symlinks / escrita em cache | Nenhum caminho explorável encontrado | **Info** |
| JSON não confiável / prototype pollution | Nenhum problema explorável encontrado | **Info** |
| Injeção de HTML/rich text na UI | Prevenida com `Text.PlainText` | **Info** |
| Segredos, tokens, analytics, telemetry | Nenhum encontrado | **Info** |
| Privacidade de dados do usuário | Exposição inerente ao produto, bem como dois logs com URL completa | **Médio** |

**Não há achados de severidade Alta ou Crítica.** O plugin não contém analytics, beacon, crash reporter, cookie, chave de API, bearer token nem cabeçalho `Authorization`. Todo o tráfego de runtime é HTTPS via `curl` com argumentos separados (sem interpolação de texto do usuário em shell), e os dados enviados são os necessários para previsão, radar e busca de lugares.

Os principais pontos de atenção são de **privacidade**, não de exploração: coordenadas precisas enviadas aos provedores, geolocalização por IP, texto digitado na busca, dados persistidos em disco e dois avisos no journal que incluem a URL com coordenadas.

---

## 2. Achados de privacidade

### P1 — Coordenadas e horário local enviados aos provedores — **Médio**

`Model.js:484-506` constrói as URLs:

```js
function roundCoord(value) { return Math.round(Number(value) * 10000) / 10000 }
function coordQuery(location) {
  return "lat=" + roundCoord(location.latitude) + "&lon=" + roundCoord(location.longitude)
}
function forecastUrl(location) {
  var url = MET_BASE + "/locationforecast/2.0/complete?" + coordQuery(location)
  if (plausibleElevation(location.elevation)) url += "&altitude=" + Math.round(location.elevation)
  return url
}
```

- Precisão de 4 casas decimais (~11 m). Altitude opcional é validada (`-500..9000`) e arredondada.
- `sun`/`moon` (`Model.js:513-521`) acrescentam `date=<data local>` e `offset=±HH:MM` (`Model.js:438-441`, `:460-466`), revelando fuso/horário local.
- Triggers: carga do cache, mudança de local, relógio de 1 min, reconexão, abertura do painel, refresh manual (`Service.qml:103-112`, `:149-164`, `:267-279`; `BarWidget.qml:117-122`).
- **Mitigação existente:** arredondamento, limites numéricos, HTTPS e User-Agent próprio (`Model.js:15-21`). Nome do lugar **não** é enviado ao MET/yr/SMHI/FMI/RainViewer.

### P2 — Geolocalização por IP — **Médio**

`Model.js:1072-1076` define:

```js
var GEO_URL = "https://geo.omarchy.org/"
function geoCommand(agent) {
  return cappedCurl(["-fsS", "--max-time", "4", "-A", agent, "--url", GEO_URL])
}
```

- Executado quando `weather.json` não tem nome/coordenadas, na primeira leitura, ao reconectar e a cada 30 min (`Service.qml:1166-1205`, `:149-158`); ignorado quando offline.
- Nenhum parâmetro é enviado: a entrada é o IP público. A resposta fica só em memória e **nunca é salva** (`Model.js:1064-1067`), para manter o modo automático.
- Não há log do stdout/stderr desse processo no plugin.

### P3 — Texto de busca enviado ao Open-Meteo — **Médio/Baixo**

`Model.js:527-547`:

```js
var MAX_SEARCH_LENGTH = 100
function geocodeUrl(query, lang) {
  return "https://geocoding-api.open-meteo.com/v1/search?name=" + encodeURIComponent(searchQuery(query))
    + "&count=6&format=json&language=" + strings(lang).geocode
}
```

- O texto digitado é limitado a 100 unidades UTF-16, aparado, livré de surrogates órfãos e codificado na URL.
- Disparado após 300 ms de debounce (`Panel.qml:846-849`, `:247-276`; `Service.qml:675-700`).
- Consulta e resultados ficam em memória; **o texto nunca é logado nem persistido** pelo plugin. O servidor Open-Meteo, evidentemente, vê a consulta.

### P4 — Dados persistidos localmente — **Médio**

| Caminho | Conteúdo | Observações |
| --- | --- | --- |
| `${XDG_CACHE_HOME:-~/.cache}/weather-plus/cache.json` | Corpos de API (forecast, nowcast, sun, moon, yrObs, yrNow); chaves são URLs com coordenadas/data/offset; elev; preferências | Escrita atômica; loaded com whitelist de chaves (`Model.js:625-686`, `Service.qml:120-122`, `:386-405`, `:1246-1249`) |
| `${XDG_CACHE_HOME:-~/.cache}/weather-plus/warnings.json` | Alertas por provedor, chave com coords/idioma, ETag/Last-Modified, ids CAP | Escrito só quando muda; validação estrita (`Model.js:2100-2159`) |
| `~/.local/state/omarchy/settings/weather.json` | Local explícito: nome, latitude, longitude | Arquivo compartilhado com o widget nativo; escrito pelo helper `omarchy-weather-location --set` (`Service.qml:713-714`, `:752-755`) |
| `~/.local/state/omarchy/settings/weather-plus-favorites.json` | Até 8 favoritos: nome, descrição, lat/lon, elevação | Escrita atômica, limites e coords arredondadas (`Model.js:1122-1179`, `Service.qml:1215-1223`) |
| `${XDG_CACHE_HOME:-~/.cache}/weather-plus/tiles/` | `b_*.png` (OSM), `r_*`, `f_*`, `c_*` | x/y/z revelam área visualizada; radar podado após 2 h, OSM após 30 dias (`Model.js:2506-2517`, `:2989-3012`) |
| `${XDG_CACHE_HOME:-~/.cache}/weather-plus/terminal-map/` | Config, estado e tiles do tmaps usado pelo botão **↗** | Isolado por `TMAPS_CONFIG`, `XDG_STATE_HOME` e `XDG_CACHE_HOME`; places e última view do tmaps do usuário não são tocados |
| `${XDG_CACHE_HOME:-~/.cache}/weather-plus/terminal-frame/` | Tiles vetoriais do renderer braille embutido | Cache separado do tmaps interativo; nenhuma preferência do usuário é gravada |

Raios ficam apenas em memória (`Service.qml:876-882`). O arquivo de favoritos e o cache não contêm segredos.

### P5 — URLs com coordenadas no journal — **Médio**

`Service.qml:325-326` e `:369`:

```qml
if (response.status === 203)
  console.warn("weather-plus: " + kind + " API version is deprecated: " + url)
...
if (response.status === 403) console.warn("weather-plus: 403 Forbidden for " + url)
```

Essas duas mensagens incluem a URL completa (`lat`, `lon`, data e offset). Além disso, `Service.qml:1278-1281` repassa stderr cru do curl; mensagens de erro do curl podem conter a URL. É um vazamento local de localização para o journal do usuário, não para terceiros.

**Recomendação:** registrar apenas `kind`, status e host, ou mascarar os parâmetros de consulta; candy sanitizar stderr antes de logar.

### P6 — Dados de rede e validadores — **Baixo**

- Feeds SMHI/FMI são globais, sem dados do usuário (`Model.js:1663-1665`); condicionais usam `If-None-Match`/`If-Modified-Since` (`Model.js:586-591`).
- Tiles OSM/RainViewer e `tiles.yr.no` não enviam coords explícitas, mas `z/x/y` identificam a área central do mapa.
- O User-Agent contém apenas `weather-plus/<versão> github.com/nameproof/weather-plus` (`Model.js:15-21`). IP, DNS e SNI são metadados de transporte inevitáveis.
- Backoff de 10 min em HTTP 429 (`Service.qml:361-367`, `:582-588`), jitter, skip offline e radar/alertas só com painel aberto reduzem volume de requisições.

### P7 — Ausência de telemetry — **Info (negativo)**

Nenhum SDK de analytics, beacon, pixel, update-check, Sentry/Segment/GA, cookie ou token foi encontrado em `*.js`, `*.qml`, `*.py`, `*.sh` ou `manifest.json`. Identificadores enviados são: versão do plugin no UA, validadores emitidos pelo servidor e IDs de execução do provedor de tiles.

---

## 3. Achados de segurança

**Nenhum achado explorável de severidade Baixa, Média, Alta ou Crítica.** Abaixo, os controles verificados e os ataques que eles impedem.

### S1 — Injeção de comando e de opções — **Info**

- Corpos de shell são constantes; valores não confiáveis são argumentos posicionais: `cappedCurl` (`Model.js:564-570`), `frameComposeCommand` (`Model.js:2875-2926`), `tileDownloadCommand` (`Model.js:3004-3041`). Não há `shell:` em `Service.qml`; `FetchProcess` recebe argv.
- Busca: trim/cap 100/`encodeURIComponent` e URL passada como único valor de `--url` (`Model.js:527-546`, `:595-597`).
- Mudança de local: `omarchy-weather-location --set <nome> <coords>` por argv (`Service.qml:714`, `:752-755`); o helper usa `jq --arg` e trata o nome como valor.
- Notificações: `Model.js:3057-3068` remove hífens iniciais do título e `Service.qml:759-768` usa argv, evitando option injection no helper.
- `cappedCurl` usa `--proto =https --globoff --url` (`Model.js:566`, `:3025-3027`), sem redirecionamentos (`-L`) em runtime.

### S2 — SSRF e allowlist — **Info**

- Endpoints de runtime são constantes (`Model.js:22`, `:544-546`, `:1072-1076`, `:1663-1665`, `:2385-2398`).
- URLs de tiles vindas de JSON são checadas por origem HTTPS exata e caracteres proibidos (`Model.js:2568-2578`); índice yr.no validado contra origem padrão, janela de tempo e limites (`Model.js:2615-2635`); RainViewer exige `host` fixo e `path` `/^\/v2\/radar\/[0-9a-f]{6,32}$/` (`Model.js:2642-2658`).
- Re-validação imediatamente antes do download (`Model.js:3004-3041`).
- Cabeçalhos condicionais vindos de resposta não injetam novos cabeçalhos: blocos são divididos em `\r\n`/`\n` antes da extração (`Model.js:602-619`).

### S3 — Path traversal e symlinks — **Info**

- `cacheGuardScript` recusa cache/tiles symlinkados ou não-diretórios (`Model.js:2975-2987`), aplicado em setup, composição e download.
- Nomes de arquivo derivam de ids numéricos e são revalidados por regex: `^f_[[:alnum:]_-]+[.]png$`, `^r_...`, `^[rb]_...` (`Model.js:2889-2897`, `:3017`). Sem `/`, `..` ou metacaracteres.
- `mktemp -d` + `trap`, checagem `-f -s ! -L`, `mv -fT`, `ulimit -f` e `--remove-on-error` (`Model.js:2883-2914`, `:3011-3030`).
- Scripts de manutenção também são protegidos: `scripts/dev-sync:14-23` recusa destino symlinkado antes de `rsync --delete`; `scripts/build-basemap.py:206-238`, `:659-674` usa `mkstemp`, `os.replace`, `lstat`, `O_NOFOLLOW` e argv curl.

### S4 — JSON não confiável — **Info**

- `parseJson` aceita só objetos e captura erro (`Model.js:902-909`); `ownValue` impede acesso a `__proto__` (`Model.js:379-383`); `scalarText`, `boundedText` e `numericDetails` removem controles e limitam tamanho/finitude (`Model.js:385-389`, `:880-900`).
- Cache com whitelist e exclusão explícita de `__proto__` (`Model.js:655-686`); alertas revalidados (`Model.js:2100-2159`); limites em geocoding, locais, raios e séries (`Model.js:1036-1110`, `:1824-2068`, `:2250-2275`).
- Limite de 8 MiB para APIs e 1 MiB para tiles antes do parsing (`Model.js:549-571`).

### S5 — UI e notificações — **Info**

- Texto de provedor, busca, local, avisos e status do radar usa `Text.PlainText` (`Panel.qml:426-523`, `:749-757`, `:1306-1322`, `:2041-2115`, `:2360-2369`, `:2452-2464` etc.). As exceções verificadas contêm apenas strings fixas ou valores da própria ferramenta.

### S6 — Segredos e permissões — **Info**

- Sem chaves/tokens/senhas no código. `yrPresentationToken` (`Service.qml:970`) é token interno de prontidão de imagem, não segredo.
- Estado escrito em diretórios do usuário com escrita atômica (`Service.qml:644-648`, `:1215-1223`, `:1245-1249`). Não foi verificada uma chamada explícita de `chmod 0600`; recomendado abaixo.

### Notas de defesa em profundidade (não contadas como achados)

- `cacheGuardScript` não resolve a cadeia completa de diretórios acima da raiz do plugin (`Model.js:2975-2981`). Exigiria controle de escrita no diretório de cache do usuário para explorar.
- `parseLightning` não tem limite explícito de eventos antes de ordenar (`Model.js:2250-2275`); o limite de 8 MiB da resposta já limita o trabalho. Um `events.length <= N` tornaria o limite intencional.

---

## 4. Plano de ação recomendado (prioridade)

1. **Mascarar URLs nos logs** — `Service.qml:326`, `:369` e stderr em `:1280`. Logar `kind`, status e host; nunca `lat`/`lon`/`date`/`offset`. Adicionar teste de regressão.
2. **Controle do usuário sobre dados** — opção para reduzir coordenadas (2–3 casas) e/ou desativar geolocalização por IP e busca online, documentando o que cada provedor recebe.
3. **Permissões** — garantir `0700` nos diretórios e `0600` em `cache.json`, `warnings.json` e `weather-plus-favorites.json` (o `weather.json` é compartilhado com o Omarchy e não deve ser alterado pelo plugin).
4. **Limites explícitos** — cap de eventos de raios em `parseLightning`; `realpath`/`lstat` em toda a cadeia do diretório de cache.
5. **Documentação** — incluir no README uma seção de privacidade com a tabela de endpoints e dados enviados.

---

## 5. Apêndice A — integração opcional com tmaps

Após a auditoria, foi acrescentada a opção de abrir um mapa OSM braille no terminal (`tmaps`) sem alterar o radar QML. O novo caminho foi revisado com os mesmos critérios:

- `Model.js` — `terminalMapCommand()` (`Model.js:3055-3105`) monta um `bash -c` com corpo constante e coordenadas/zoom como argumentos posicionais.
- Validação: regex numérica e limites via `awk` (`|lat| ≤ 90`, `|lon| ≤ 180`, `0 ≤ zoom ≤ 20`) antes de qualquer uso; valores com `;`, espaço ou TOML injection são rejeitados.
- Isolamento: config, cache e estado do tmaps ficam em `~/.cache/weather-plus/terminal-map/`, com `TMAPS_CONFIG`, `XDG_STATE_HOME` e `XDG_CACHE_HOME` próprios; os places/last view do usuário no tmaps não são tocados.
- Escrita: diretórios protegidos por `cacheGuardScript`, arquivos TOML em `mktemp` com `mv -fT` atômico (substitui links plantados em vez de escrever através deles).
- Execução: binário do tmaps resolvido por `command -v`; terminal escolhido de lista fixa (`foot`, `kitty`, `alacritty`, `ghostty`, `wezterm`, `xterm`, `x-terminal-emulator`) ou `WEATHER_PLUS_TERMINAL` com allowlist. Cadeias de comando com shells arbitrários não são aceitas.
- Privacidade: **somente coordenadas arredondadas a 4 casas** saem do plugin (`Service.qml` usa `Model.roundCoord`); nenhum nome de lugar, frame de radar, token ou preferência é passado. O tmaps, por sua vez, buscará tiles vetoriais na OpenFreeMap para a área —processamento fora do plugin e sujeito à política daquele serviço.
- Teste de regressão em `tests/security.test.js`: grava config/view com tmaps e terminal falsos, rejeita coordenadas malformadas/fora de alcance e verifica o código de erro quando o binário falta.

**Severidade dos achados acrescentados:** nenhuma. A única consideração restante é a mesma do P1/P6: abrir o mapa no terminal provê ao provedor de tiles do tmaps a área visualizada, além de IPs — inerente ao recurso, opcional e documentado no README.

### Apêndice B — braille embutido e janela tmaps posicionada

Depois da primeira auditoria, **Terminal** passou a desenhar o braille dentro do próprio painel; **↗** (ou o IPC `terminalWindow`) abre a TUI completa do tmaps junto ao mapa. O novo caminho foi revisado com os mesmos critérios:

- `tools/terminalmap-frame/src/main.rs`: wrapper Rust de ~110 linhas em torno do SDK do `terminalmap` (dependência fixada no `Cargo.lock`). Recebe exatamente cinco argv, valida lat/lon/zoom/colunas/linhas com limites numéricos e tamanho, e remove escapes ANSI/CSI/OSC antes de imprimir o frame em Unicode para o `Text.PlainText` do QML. Não lê stdin, config do usuário nem outras variáveis de ambiente além de `XDG_CACHE_HOME` para o cache de tiles. `scripts/install-terminalmap-frame` compila sem sudo e instala em `~/.local/bin/weather-plus-terminalmap-frame`.
- `Model.js` — `terminalFrameCommand()` usa corpo de `bash -c` constante, `timeout 60s`, argv validados por regex e limites (`|lat| ≤ 90`, `|lon| ≤ 180`, `0 ≤ zoom ≤ 20`, `10 ≤ colunas ≤ 400`, `5 ≤ linhas ≤ 300`) e `XDG_CACHE_HOME` isolado em `~/.cache/weather-plus/terminal-frame/cache`. O binário é resolvido por `command -v`; nunca se aceita uma string de shell do usuário.
- Cores: o SDK já atribui cores ANSI a rótulos, mas o helper as remove e divide o frame em duas camadas alinhadas — braille e nomes de lugares — separadas por um separador de registro (`U+001E`) na saída. `Service.qml` separa as camadas antes do QML; `Panel.qml` desenha os nomes em `Color.accent` sobre o mapa na cor normal do texto. Nenhum texto de tile é interpretado como marcação: tudo vai para `Text.PlainText`. Testes Rust locais (`cargo test` no helper) cobrem a divisão e a remoção de ANSI.
- `Model.js` — `terminalMapCommand()` recebe geometria e `appId` gerado internamente, ambos validados por regex (inteiros para a geometria; `weather-plus-tmaps-<n>-<n>` para o id), lança `foot --app-id` (ou o terminal permitido por allowlist) e posiciona a janela só com `foot` no Hyprland: localiza a janela pelo class via `hyprctl clients -j | jq --arg`, usa os dispatchers Lua `hl.dsp.window.{float,resize,move}` no Hyprland 0.57+ e mantém os dispatchers de string como fallback. A janela externa é apenas reposicionada/redimensionada — não há fusão com o painel.
- IPC: `omarchy.weather visual` e `terminal` selecionam o modo no painel; `terminalWindow` abre a janela externa. O modo Terminal **não desenha chuva**: nowcast, raios e alertas continuam exclusivamente no modo Visual, como antes.
- Privacidade: continuam saindo do plugin **somente coordenadas arredondadas a 4 casas** e o zoom. Nenhum nome de lugar, frame de radar ou preferência é passado ao renderer ou ao tmaps. Ambos os consumidores buscam tiles vetoriais na OpenFreeMap para a área — inerente ao recurso, opcional e documentado no README.
- Testes em `tests/security.test.js`: terminal e `hyprctl` falsos cobrem as flags do `foot`, o `app-id`, os dois caminhos de dispatcher, a validação de geometria/app-id, os argv do renderer, a rejeição de valores malformados/fora de alcance, o cache isolado e o código de erro quando o binário falta.

**Severidade dos achados acrescentados:** nenhuma. O único risco é o já descrito em P6 (a área visualizada fica visível ao provedor de tiles por IP), agora com dois consumidores opcionais em vez de um.

## 6. Conclusão

O código apresenta uma postura de segurança sólida: nenhuma injeção, SSRF, traversal ou rich-text explorável foi encontrado, e há testes dedicados (`tests/security.test.js`) que cobrem grande parte desses controles. O risco residual é sobretudo de **privacidade inerente ao produto** — o plugin precisa da localização para funcionar — e pode ser reduzido com mascaramento de logs e controles explícitos do usuário, sem alterar a funcionalidade do radar nem os shaders.
