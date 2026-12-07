# PATCHBAY — Análise Técnica, Arquitetura e Plano do Motion Playground

Documento de revisão da especificação v1.0 · Status: **aguardando aprovação** · Nenhum código de produção foi escrito.

---

## 0. Resumo executivo

1. A especificação é sólida em intenção, e quase tudo é possível no iOS 26. Mas três pontos precisam mudar antes de escrever código: **refração do que está atrás do vidro**, **"Audiovisual" sem áudio definido** e **transferências em background**.
2. As 12 referências têm uma linguagem em comum que a spec não nomeia: **dot-matrix / dither / halftone**. Ícones pixelados, mosaicos pontilhados, esferas de pontos e partículas que se alinham a uma grade. Proponho tornar isso o **DNA visual do PATCHBAY** e construir um único motor para ele, o **DotField Engine**, em vez de seis shaders isolados.
3. O iOS 26 já entrega nativamente parte do que a spec planeja escrever à mão: Liquid Glass (`glassEffect`), zoom transitions, `TextRenderer`, `KeyframeAnimator`, shaders SwiftUI `[[stitchable]]`, `Spring` analítico e `CAMetalDisplayLink`. Usar o nativo onde ele é melhor libera o orçamento para os efeitos que realmente precisam de Metal.
4. **Bloqueio prático:** este ambiente é Windows. Apps iOS 26 exigem Xcode 26 em macOS, e haptics, ProMotion e performance de Metal só podem ser validados em iPhone físico. Posso escrever o código aqui, mas não compilar nem rodar. Ver §9.

---

## 1. O que as referências realmente pedem

Extraí 16 quadros de cada vídeo. As durações abaixo são estimadas a partir dos quadros, não medidas em frame exato.

| # | Referência | Comportamento observado | Técnica necessária | Uso no PATCHBAY |
|---|---|---|---|---|
| 1 | Toggle sol/lua | Ícone pixelado se desfaz em pontos e se reagrupa como outro ícone. Luz de borda (rim light) quente no Light e lavanda no Dark contorna o thumb. A cena inteira troca de iluminação. | Partículas com "home positions" amostradas de dois bitmaps + shader de rim light + transição de tema coordenada | `PhysicalToggle`, troca de tema |
| 2 | Mosaico de armazenamento | Barra segmentada; cada categoria tem textura pontilhada própria. Cresce enquanto "calcula", contador sobe junto. Foco numa categoria escurece as outras. Limpar dissolve o segmento em pontos que escapam para a direita e o contador desce. | Shader de padrão por categoria + DotField (dissolve) + contador animado | `TransferMosaic`, uso de dados |
| 3 | Adicionar pessoas | "+" vira "×"; popover nasce do botão com blur; avatar escolhido voa da lista para a pilha; valores se recalculam rolando. | Morph com `matchedGeometryEffect` + blur + rolling numbers | Pareamento, adicionar dispositivo |
| 4 | Menu contextual | Menu cresce a partir do botão "…", itens entram em cascata com blur. Ao escolher uma ação, o menu colapsa e vira um toast no topo com "Undo". | Morph menu→toast (shared geometry) + stagger | `ContextualMenu`, `FloatingNotification` |
| 5 | Controle segmentado | Pílula desliza; barra de distribuição reproporciona; linhas trocam conteúdo com blur cruzado. | Spring + `contentTransition` + layout animado | `MorphingSegmentedControl` |
| 6 | Cupom dissolvendo | Cupom vira poeira que viaja numa curva até o total; o total re-rola e ganha uma tag; aparece o banner "applied". | **Overlay de FX global** (voo entre views) + DotField + rolling digits | Arquivo enviado e "chegando" ao destino |
| 7 | "+" → grade de ações | Fundo recua e desfoca (profundidade); cards entram em cascata; fechar inverte. | Escala + blur do fundo + stagger | Ações rápidas, menu de envio |
| 8 | Dial de valor e verificação | Dígitos rolam com blur; régua com ticks (pede haptic por tick). Texto de verificação aparece em streaming com checks. Os checks voam até um anel no avatar. | `TextRenderer` por glifo + haptic de detentes + voo de elementos | Confirmação de pareamento, verificação de dispositivo |
| 9 | Pipeline de deploy | Etapas empilhadas que sobem e colapsam. Cada etapa tem uma barra de fluxo pontilhado com cor própria; falha vira ruído vermelho. | Shader de fluxo (flow) + stack animado + estado de erro | Fases de transferência (fila → envio → verificação → concluído) |
| 10 | Segurar para deletar | Barra segmentada enche enquanto segura, com contagem regressiva. Soltar faz a barra decair. Ao completar, "Project deleted" com check e a barra se dissolve. | Gesto de long-press contínuo + física de decaimento + haptic crescente | Ações destrutivas (esquecer dispositivo, cancelar transferência) |
| 11 | Esfera de pontos | Esfera de pontos com estados (Idle, Listening, Thinking, Searching, Speaking, Done, Error) e três estilos (Moon, Ripple, Drape). | Point cloud 3D em Metal, deformado por estado | **`DeviceNode`**: descoberta, conectando, transferindo, erro |
| 12 | Varredura holográfica | Onda iridescente/halftone varre o card na ação e o revela no estado de sucesso. | Shader `layerEffect` com tempo + máscara | Momento de conclusão (Burst / Success) |

**Conclusões das referências:**
- A cor é rara e sempre tem significado. A UI é monocromática; cada categoria ou estado recebe uma cor.
- O vidro aparece pouco. O que domina é **pontos, grade e luz**. A spec dá mais peso ao vidro do que as referências.
- Quase toda transição usa **blur + escala + opacidade** juntos, nunca opacidade sozinha.
- Números nunca "trocam": eles **rolam**.
- Os estados de erro são texturais (ruído vermelho, pontos desordenados), não apenas cor. Isso resolve de graça o requisito de "não depender só de cor".

---

## 2. Viabilidade no iOS 26, por recurso

✅ viável nativamente · 🟡 viável com custo ou cuidado · 🔴 não viável como descrito

| Recurso da spec | Status | Como / ressalva |
|---|---|---|
| Springs com presets | ✅ | `Spring(response:dampingRatio:)` e `Spring(mass:stiffness:damping:)`. `Spring` também calcula `value(…time:)`, `velocity(…)` e `settlingDuration`, então o motor customizado reusa a mesma matemática do SwiftUI. |
| Interrupção preservando velocidade | ✅ | Animações spring do SwiftUI retarget-am com velocidade. Nos casos customizados, o protocolo `CustomAnimation` dá acesso à velocidade. |
| Drag com resistência e projeção | ✅ | `DragGesture.Value.velocity` e `predictedEndTranslation`, mais rubber-banding próprio. |
| Transições espaciais card → tela | ✅ | `.navigationTransition(.zoom(sourceID:in:))` com `matchedTransitionSource` (interativo, com dismiss por gesto). `matchedGeometryEffect` para morphs dentro da mesma hierarquia (botão → menu, menu → toast). |
| Glass / materiais | ✅/🟡 | `glassEffect`, `GlassEffectContainer` e `glassEffectID` (morph entre formas de vidro) são nativos no iOS 26. Recomendo usá-los e não recriar vidro do zero. |
| **Refração do que está atrás do vidro** | 🔴 | Não existe API pública para ler o backdrop arbitrário de uma view. Shaders SwiftUI só amostram a **própria** layer. Só é possível refratar o que **nós mesmos renderizamos** (fundo Metal próprio ou um container ao qual aplicamos `layerEffect`). Proposta: refração apenas sobre cenas nossas (background do dashboard, DotField) e Liquid Glass nativo para o resto. |
| Shaders (glow, distortion, flow, dither) | ✅ | Funções `[[stitchable]]` via `.colorEffect`, `.distortionEffect` e `.layerEffect`. São stateless e dirigidas por tempo, o que basta para a maioria dos efeitos. Pré-compilar para evitar o hitch na primeira execução. |
| Partículas com estado (simulação) | ✅ | `MTKView`/`CAMetalLayer` em `UIViewRepresentable`, compute kernel e layer transparente (premultiplied alpha). |
| Partículas que voam **entre views** (ref. 6) | 🟡 | Exige uma camada de FX global sobre o app, com coordenadas convertidas por `onGeometryChange`/anchors. É viável, mas precisa ser arquitetura e não um hack (§4.4). |
| Dissolver **qualquer** view em partículas | 🟡 | `ImageRenderer` não captura direito views com UIKit por baixo nem materiais/blur, e roda na main thread. Estratégia: snapshot de baixa resolução feito **antes** da animação para views simples; fonte procedural (símbolo, texto, forma + paleta) para o resto. |
| Rolling digits / texto em streaming | ✅ | `.contentTransition(.numericText(value:))` para o básico e `TextRenderer` (por glifo, com blur e offset) para o nível das referências 6 e 8. |
| Sequências temporizadas (conexão 0–800 ms) | ✅ | `KeyframeAnimator`/`PhaseAnimator` e `withAnimation(…completion:)`, ou uma timeline própria (§4.3). |
| 120 Hz | 🟡 | Requer `CADisableMinimumFrameDurationOnPhone = YES` no Info.plist e `preferredFrameRateRange` no display link. ProMotion existe só em parte dos iPhones compatíveis com iOS 26. **60 Hz é a base real**, 120 Hz é o bônus. |
| Render sem travar a main thread | ✅ | `CAMetalDisplayLink` (iOS 17+) permite renderizar em thread dedicada. Pausar views Metal quando ociosas (crítico para bateria). |
| Core Haptics | ✅/🟡 | `CHHapticEngine` com padrões e AHAP. O engine para quando o app vai para background e quando o áudio é interrompido, então é preciso tratar `stoppedHandler`/`resetHandler`. Haptics ficam suprimidos enquanto o microfone grava. Há latência de inicialização, então o engine deve ser pré-aquecido. Validar no aparelho como ele interage com a chave "System Haptics" e oferecer um toggle próprio de qualquer forma. |
| Sincronia visual + tátil | 🟡 | É possível ancorar os dois no mesmo host time, mas a latência do atuador varia por modelo. Calibrar no Haptic Lab. |
| "Sincronização **audiovisual**" | ❓ | A spec não define som. Precisa de decisão (§10). AHAP aceita áudio junto do padrão tátil. |
| Thermal / adaptive quality | ✅ | `ProcessInfo.thermalState`, `isLowPowerModeEnabled` e tempos de GPU do `MTLCommandBuffer` (`gpuStartTime`/`gpuEndTime`). |
| Reduce Motion e afins | ✅ | `accessibilityReduceMotion`, `reduceTransparency`, `differentiateWithoutColor` e `colorSchemeContrast`. |
| VoiceOver em views Metal | 🟡 | Views Metal são invisíveis para o VoiceOver. Cada componente precisa de elementos de acessibilidade próprios (label, value, traits) e de anúncios de progresso com throttle. |
| **Transferência em background** | 🔴/🟡 | O iOS suspende o app pouco depois que ele vai para background (`beginBackgroundTask` dá alguns segundos). Sockets locais do Network.framework **não continuam** em background. Um **Web Client servido pelo iPhone** só funciona com o app em primeiro plano. Isso afeta o produto, não só a UI. Live Activities podem mostrar progresso, mas não mantêm o socket vivo. |
| Bonjour / rede local | ✅ | Exige `NSLocalNetworkUsageDescription` e `NSBonjourServices`, mais um prompt de permissão que precisa de UX própria (e é um ótimo momento para motion). |
| SwiftData + actors | ✅ | `@ModelActor` para trabalho fora da main thread. `ModelContext` não é Sendable. |

---

## 3. Riscos, lacunas e melhorias na especificação

### 3.1 Riscos arquiteturais
1. **Animação vs. realidade em transferências rápidas.** Um arquivo de 40 KB termina em ~30 ms, e o ciclo cinematográfico de cinco fases mentiria ("ainda transferindo" depois de pronto) ou atrasaria o usuário. Proposta de regra: **o visual pode ficar atrás da realidade, nunca à frente, e nunca bloqueia a próxima ação**. Transferências abaixo de um limiar usam uma coreografia comprimida.
2. **Progresso de rede é ruidoso.** Proposta: um *progress follower* criticamente amortecido que suaviza, mas é limitado por `min(visual, real)`. Ele nunca passa o valor real.
3. **Arquitetura dirigida por eventos pode dessincronizar.** Se um `transferCompleted` se perde (o app foi suspenso, por exemplo), a animação fica presa. Proposta: **animações derivam de transições de estado, não de eventos**. Eventos alimentam um estado; o coreógrafo observa `(estadoAnterior → estadoNovo)` e escolhe a coreografia. Isso é idempotente, interrompível e testável.
4. **O `MotionEvent` da spec mistura domínio e UI** (`buttonPressed` ao lado de `transferCompleted`). Separar em `DomainEvent` (rede, transferência), `InteractionEvent` (gesto) e `Choreography` (o que tocar).
5. **Concorrência.** Várias transferências simultâneas precisam de uma visualização agregada e de um teto de partículas global, não por componente.
6. **Custo de shaders SwiftUI animados com `TimelineView`.** O body é reavaliado a cada frame, então ele precisa ser pequeno e isolado. Senão o problema vira CPU, não GPU.
7. **O spike de rede chega tarde demais no roadmap.** As limitações de background e Web Client podem mudar o produto. Proponho um spike curto de rede **em paralelo** à Fase 1, sem UI.

### 3.2 Lacunas na spec
- **Tipografia:** nenhuma fonte definida. As referências usam grotesca neutra + numerais tabulares, às vezes mono. Falta escala tipográfica, pesos e fonte para números.
- **Neutros:** a paleta tem nomes (Porcelain, Obsidian…) mas não tem hex. Faltam rampas de neutros e tokens de superfície e borda por tema.
- **Spacing, radius e elevation:** citados na estrutura, sem valores.
- **Categorias do mosaico de transferência:** quais são? Sugestão: Imagens, Vídeo, Documentos, Áudio, Arquivos compactados, Outros, cada uma com cor e **textura de pontos** própria.
- **Som:** sim ou não?
- **Estados de erro e cancelamento das coreografias:** o que a partícula faz quando a transferência falha no meio do "Flow"? (Sugestão inspirada nas refs. 9 e 10: o fluxo perde coesão e vira ruído vermelho que decai; no cancelamento, as partículas voltam à origem.)
- **Duração do Motion Profile vs. spring:** springs não têm duração fixa. Os intervalos "180–260 ms" devem virar **tempo de assentamento alvo** (`settlingDuration`).
- **`MotionPreset`:** `damping: 0.88` é ambíguo (dampingRatio ou coeficiente?). `blendDuration` tem efeito limitado no SwiftUI moderno. Proposta: `response` + `dampingRatio` como interface do designer, convertidos internamente para mass/stiffness/damping.
- **Dispositivos-alvo:** a matriz de teste (modelo mínimo, com e sem ProMotion) não foi definida.
- **Localização:** pt-BR / en? A direção dos fluxos em RTL?
- **iPad:** fora de escopo?

### 3.3 Melhorias propostas
- **DotField Engine** como primitivo único (§4.2). Toggle, mosaico, dissolve, flow, assemble, burst e a esfera do dispositivo são todos "pontos com uma posição-alvo". Isso é um único motor com modos, não seis sistemas.
- **Coreografias como dados** (`CueSheet`): uma coreografia declara faixas visuais e táteis sobre o mesmo eixo de tempo. É a resposta real para a sincronia.
- **MotionClock injetável:** permite câmera lenta, pausa e scrub frame-a-frame no Playground, e testes determinísticos.
- **Pipeline Lab → código:** valores afinados no Playground são exportados como JSON e viram tokens versionados no Design System. O designer afina, o código consome.
- **Usar o nativo onde ele já é excelente** (Liquid Glass, zoom transition, `TextRenderer`) e gastar a energia no que é assinatura do PATCHBAY.

---

## 4. Arquitetura de implementação proposta

### 4.1 Módulos (Swift Packages locais)

```
PATCHBAY/
├── Apps/
│   ├── Patchbay/                 ← app distribuído
│   └── PatchbayLab/              ← Motion Playground (target separado, nunca vai para a App Store)
│
└── Packages/
    ├── PBFoundation/             ← utilitários, logging (os_signpost), MotionClock
    ├── PBDesignSystem/           ← tokens, temas, tipografia, materiais, componentes
    │     depende de: PBMotion, PBRender, PBHaptics
    ├── PBMotion/                 ← física e coreografia (Swift puro + SwiftUI, sem Metal)
    │     ├── Physics/            ← SpringSolver, Decay, RubberBand, VelocityTracker, ProgressFollower
    │     ├── Gestures/           ← modificadores de drag/press físicos
    │     ├── Transitions/        ← blur-scale-fade, morphs, stagger
    │     ├── Choreography/       ← CueSheet, Choreographer, Timeline
    │     └── Policy/             ← ReduceMotion, QualityTier
    ├── PBRender/                 ← Metal
    │     ├── Core/               ← RenderContext (device, queue, pipeline cache), FrameScheduler, BufferPool
    │     ├── DotField/           ← simulação, emissores, amostragem de formas, renderer
    │     ├── Shaders/            ← .metal: stitchable (SwiftUI) + compute/render (MTK)
    │     ├── FXOverlay/          ← camada global para voos entre views
    │     └── Quality/            ← QualityGovernor (frame time, térmico, low power)
    ├── PBHaptics/                ← Core Haptics: engine, padrões, AHAP, calibração
    ├── PBDomain/                 ← modelos, casos de uso, eventos (zero dependência de UI)
    └── PBInfrastructure/         ← Network.framework, Bonjour, segurança, SwiftData, arquivos
```

Regras de dependência, verificáveis pelo grafo de packages:
- `PBDomain` não importa nada de UI.
- `PBMotion` não importa Metal nem Domain.
- `PBRender` não conhece regras de negócio.
- `PBHaptics` não sabe o que é uma "transferência". Ele recebe `HapticCue`.
- Só a camada **Features** traduz `DomainState → Choreography`.

### 4.2 DotField Engine (o coração visual)

```
Particle (GPU, SoA ou struct alinhada):
  position, velocity, home(target), color, size, life, seed, flags
```

- **Fontes de alvo (home):** SF Symbol ou glifo rasterizado, texto, retângulo com padrão, snapshot de view, esfera 3D (point cloud), caminho (Bézier).
- **Forças no compute kernel:** spring-to-home (assemble), curl noise (dissolve), campo de fluxo ao longo de um Bézier (flow), impulso radial (burst), arrasto e gravidade. Os modos são **pesos** dessas forças, interpoláveis. Por isso "dissolve → flow → assemble" é contínuo, não três sistemas costurados.
- **Render:** quads instanciados com SDF (círculo ou quadrado com cantos), opcionalmente alinhados a uma grade (snap-to-grid para o look dot-matrix), mais bloom leve (downsample + blur dual-Kawase) em tiers altos.
- **Buffers:** pré-alocados no `BufferPool`, triple buffering com semáforo, zero alocação por frame.
- **Ciclo de vida:** a view pausa quando o sistema está em repouso. O display link só roda enquanto há energia cinética ou uma coreografia ativa.

### 4.3 Coreografia e sincronia

```swift
// Esboço de interface, não é código final
struct Choreography {
    let id: String
    let tracks: [Track]           // .visual(Cue) | .haptic(HapticCue) | .sound(SoundCue)
    let minimumDuration: Duration  // impede "piscar" em operações instantâneas
    let interruptPolicy: InterruptPolicy // .retarget | .finishThenNext | .cancelImmediately
}

@MainActor final class Choreographer {
    func transition(from old: some ChoreographableState, to new: some ChoreographableState)
}
```

- A âncora temporal é uma só (`CACurrentMediaTime()` do MotionClock). Os eventos táteis são agendados no `CHHapticPattern` com offsets relativos a essa âncora.
- Os perfis Precise/Fluid/Cinematic viram presets de spring **e** "orçamentos" de coreografia.
- Reduce Motion troca a coreografia por uma variante com o mesmo significado (cross-fade + mudança de estado), sem desligar o haptic. O haptic continua comunicando.

### 4.4 Camadas de render (quem faz o quê)

| Camada | Responsável | Exemplos |
|---|---|---|
| **A. SwiftUI nativo** | layout, estados, springs, morphs, glass | segmented control, menu, zoom transition, rolling numbers |
| **B. Shaders SwiftUI stateless** | efeitos por pixel dirigidos por tempo | rim light, padrões dither do mosaico, varredura holográfica, ripple, ruído de erro |
| **C. Metal com estado** | simulação de partículas, point cloud 3D, bloom | DotField, DeviceNode (esfera), dissolve/flow/assemble |
| **D. FX Overlay global** | efeitos que cruzam views | arquivo → dispositivo, cupom → total |

O FX Overlay é uma única view Metal transparente na raiz, com `allowsHitTesting(false)`. Os componentes registram âncoras (origem e destino) em espaço global. O overlay só fica ativo durante voos.

### 4.5 Estado e eventos

```
Network/Transfer engine (actor) ──DomainEvent──▶ TransferStore (@Observable, estado canônico)
                                                     │
                       ┌─────────────────────────────┼─────────────────────────┐
                       ▼                             ▼                         ▼
                  SwiftUI views            Choreographer (old→new)      History (SwiftData)
                                              │            │
                                         PBRender      PBHaptics
```

A animação **lê** estado e nunca o escreve. É a regra "Metal não decide estado de negócio" da spec, aplicada estruturalmente.

### 4.6 Qualidade adaptativa

O `QualityGovernor` observa o p95 do tempo de GPU e CPU em janela móvel, o `thermalState` e o low power mode, com **histerese** para não oscilar. A redução segue uma ordem fixa: bloom → densidade de partículas → resolução do render target → efeitos de fundo → (por último) taxa de quadros. Isso bate com o que a spec pede: preservar fluidez e cortar primeiro o que é menos importante.

---

## 5. Roadmap revisado

| Fase | Conteúdo | Mudança em relação à spec |
|---|---|---|
| **M0 — Setup** | Repositório, workspace Xcode, packages, CI (build + testes em macOS), lint, Swift 6 strict concurrency | nova |
| **M1 — Motion Playground** | Fundações de motion, render e haptics + componentes-herói, tudo dentro do Lab (§6) | une as Fases 1–3 da spec num laboratório |
| **M1.5 — Spike de rede** (paralelo, sem UI) | Bonjour, permissão de rede local, transferência ponto-a-ponto, comportamento em background, viabilidade do Web Client | **antecipado** (risco de produto) |
| **M2 — Design System** | Tokens finais (vindos do Lab), biblioteca completa de componentes, Light/Dark, acessibilidade | — |
| **M3 — Application Core** | Descoberta, pareamento, autenticação, transferência, Web Client | — |
| **M4 — Experiência avançada** | Transferências animadas reais, Spaces, Clipboard, notificações, Live Activity | — |
| **M5 — Otimização e release** | Profiling em hardware, auditoria de acessibilidade, docs, release MIT | — |

---

## 6. Primeiro milestone: PATCHBAY LAB / 001 — Motion Playground

### 6.1 Objetivo
Provar que o motor atinge o nível das referências **em iPhone real**, com componentes interrompíveis, acessíveis e medidos, antes de qualquer funcionalidade de produto.

### 6.2 Ferramentas globais do Lab (sempre visíveis)
- **HUD de performance:** FPS, tempo de frame CPU/GPU (p50/p95), contagem de partículas, estado térmico, tier de qualidade.
- **MotionClock:** velocidade de 0.1× a 1×, pausa e scrub frame-a-frame.
- **Simuladores:** Reduce Motion, Reduce Transparency, Light/Dark, tier de qualidade forçado.
- **Exportar e importar presets** em JSON, que viram tokens no Design System.
- **Gravação:** captura com ReplayKit + modo A/B (dois presets lado a lado com o mesmo gesto/clock).

### 6.3 Laboratórios

| Lab | Conteúdo |
|---|---|
| **Physics Lab** | Editor de spring (response/dampingRatio ↔ mass/stiffness/damping), gráfico da curva ao vivo, `settlingDuration`, card arrastável com rubber band + projeção de velocidade, teste de interrupção (re-tap no meio). |
| **Particle Lab** | DotField com os modos Dissolve/Flow/Assemble/Burst e transições entre eles; fonte (símbolo, texto, forma, snapshot, esfera); densidade, tamanho, ruído, curvatura do caminho, rampa de cor, snap-to-grid. |
| **Material Lab** | Liquid Glass nativo vs. superfície custom, rim light, padrões dither/halftone, varredura holográfica, refração sobre fundo próprio, cada um em Light e Dark. |
| **Transition Lab** | Botão → menu, menu → toast, "+" → grade com profundidade, card → detalhe (zoom), stagger com blur. |
| **Haptic Lab** | Editor de eventos (intensidade, nitidez, tempo), import/export AHAP, **teste de sincronia** (flash visual + pulso no mesmo anchor para calibrar o offset por modelo), detentes de régua. |

### 6.4 Componentes-herói (cada um vira um componente real do Design System)

| Componente | Referência | Critério de "pronto" |
|---|---|---|
| `PhysicalToggle` | 1 | Ícone dot-matrix sol↔lua por DotField, rim light por tema, troca de tema coordenada, haptic no "click" |
| `TransferMosaic` | 2 | Segmentos com textura por categoria, crescimento progressivo ligado a um valor real (simulado), dissolve de segmento, contador rolante |
| `HoldToConfirm` | 10 | Enche enquanto segura, decai ao soltar, haptic crescente, conclusão com check + dissolve |
| `DissolveToTarget` | 6 | Elemento vira partículas e voa pelo FX Overlay até a âncora de destino; o destino "absorve" (re-rola e pulsa) |
| `DeviceNode` | 11 | Esfera de pontos com estados Idle / Discovering / Connecting / Transferring / Done / Error |
| `MorphingMenu` + `FloatingNotification` | 4, 7 | Menu nasce do botão; ação colapsa em toast com Undo |

`MorphingSegmentedControl`, `AnimatedCounter` (rolling) e `FluidButton` entram como base de todos.

### 6.5 Ordem de implementação dentro do M1
1. **Fundação:** workspace, packages, CI, `MotionClock`, HUD, Info.plist de 120 Hz.
2. **Tokens v0 + tema Light/Dark** (só o necessário para o Lab).
3. **PBMotion:** `SpringSolver`, `VelocityTracker`, `RubberBand`, `Decay`, `ProgressFollower` (com testes unitários determinísticos) → Physics Lab.
4. **PBHaptics:** engine resiliente (pré-aquecimento, restart), cues, AHAP → Haptic Lab.
5. **PBRender Core:** `RenderContext`, `FrameScheduler` (`CAMetalDisplayLink`), `BufferPool`, `QualityGovernor`.
6. **DotField v1** (compute + render instanciado) → Particle Lab.
7. **Biblioteca de shaders stateless** (rim, dither, holo, ripple, noise) → Material Lab.
8. **Choreographer + CueSheet** → Transition Lab.
9. **Componentes-herói,** na ordem: `FluidButton` → `PhysicalToggle` → `HoldToConfirm` → `TransferMosaic` → `MorphingMenu` → `DissolveToTarget` (precisa do FX Overlay) → `DeviceNode`.

### 6.6 Definition of Done do M1
- Cada componente-herói tem: estados definidos, variante Reduce Motion, elementos de VoiceOver, Light e Dark, e interrupção no meio sem quebrar o layout.
- Em um iPhone com ProMotion: **p95 de frame ≤ 8,3 ms** nas animações-herói; em 60 Hz, ≤ 16,7 ms; nenhum hitch persistente no Instruments (Animation Hitches + Metal System Trace).
- Zero alocações por frame nos loops do DotField (verificado no Instruments → Allocations).
- Testes unitários da física (determinísticos via MotionClock) e testes de snapshot dos estados estáticos.
- Presets afinados exportados como JSON e versionados.
- Offset de sincronia tátil calibrado e registrado para os aparelhos de teste.

---

## 7. Estratégia de testes
- **Unit:** física (spring, decay, follower), máquina de coreografias (transições de estado → coreografia escolhida), regras do `QualityGovernor`.
- **Snapshot:** estados estáticos de componentes × tema × Dynamic Type × tamanhos de tela (ex.: swift-snapshot-testing). Frames intermediários são capturados com o MotionClock congelado em t.
- **Performance:** `XCTest` + `os_signpost` com métricas de hitch; Instruments em aparelho real.
- **Interação:** UI tests de cancelamento de gesto, interrupção, navegação no meio de animação, toques simultâneos.
- **Manual em aparelho:** checklist de haptics (não automatizável) por modelo.

---

## 8. Matriz mínima de aparelhos sugerida
- 1 iPhone com ProMotion (Pro recente) para o teto de qualidade e 120 Hz.
- 1 iPhone sem ProMotion e chip mais antigo suportado pelo iOS 26, como piso de performance.
- O simulador serve para layout e lógica. **Não serve** para haptics, performance de Metal nem frame pacing.

---

## 9. Bloqueio de ambiente (precisa de resposta)
Este ambiente é **Windows 10**. Para iOS 26 é preciso:
- **Mac com Xcode 26** para compilar, rodar, usar Instruments e instalar no iPhone. Alternativas: Mac na nuvem, ou CI com runner macOS (GitHub Actions) para compilar e rodar testes. CI **não** substitui o teste em aparelho.
- **iPhone físico** para haptics e ProMotion.

Sem isso, posso escrever todo o código e os testes, mas nada será compilado ou verificado. Prefiro deixar isso claro agora a entregar código "provavelmente correto".

---

## 10. Decisões tomadas (2026-12-07)

| # | Tema | Decisão |
|---|---|---|
| 1 | Ambiente | GitHub Actions (`macos-26`) para build e testes; TestFlight quando houver conta Apple Developer. Repositório público: github.com/vkfq/patchbay |
| 2 | Linguagem visual | **Pontos como identidade.** Dot-matrix, dither e halftone definem o produto; o vidro é material secundário. |
| 3 | Vidro | **Liquid Glass nativo** em barras e controles; refração customizada só sobre cenas renderizadas pelo próprio app. |
| 4 | Som | **Sons sutis e opcionais** nos momentos-chave (conexão, conclusão, erro), sincronizados com haptics pelo mesmo `CueSheet`, com opção de desligar. |
| 5 | Rede | **Spike de rede em paralelo** ao M1, sem UI. |
| 6 | Tipografia | **Fonte open source com personalidade**, embutida no app. Proposta: **Geist** (texto) + **Geist Mono** (números, dados, rótulos técnicos), licença SIL OFL. A família tem uma variante pixelada que conversa com a linguagem de pontos e pode ser avaliada para títulos e marca no Material Lab. Requisito: escalar com Dynamic Type via `Font.custom(_:size:relativeTo:)`. |

### Questões originais


1. **Ambiente:** você tem Mac + Xcode 26 e qual(is) iPhone(s)? Ou usamos CI macOS?
2. **Linguagem visual:** aprova dot-matrix/dither como DNA (mais fiel às referências), com o vidro como material secundário?
3. **Vidro:** aceita Liquid Glass nativo para chrome/controles e refração custom apenas sobre cenas que nós renderizamos?
4. **Som:** entra no escopo (pacote de sons curtos sincronizados) ou o "audiovisual" vira só "visual + tátil"?
5. **Spike de rede em paralelo ao M1:** de acordo?
6. **Tipografia:** tem fonte preferida? Se não tiver, proponho SF Pro + SF Mono (sem licença a resolver, ótima com Dynamic Type) e uma alternativa open source para dar mais personalidade.
