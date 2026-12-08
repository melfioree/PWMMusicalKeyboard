🇧🇷 Português · 🇺🇸 [English summary](#english-summary)

# Teclado Musical em Assembly ARM

Projeto avaliativo da disciplina **ELTD13A – Laboratório de Microcontroladores** (UNIFEI), sob orientação do
Prof. **Gustavo Della Colletta**. Teclado musical de ondas quadradas em assembly ARM Thumb-2 para a placa PQDB-Blue_Pill
(STM32F103C8): 17 teclas tocam notas em duas oitavas, o timbre (ciclo de trabalho) e a altura da nota são ajustáveis, e um
potenciômetro faz o efeito de bend. Aplica conceitos de microcontroladores, como PWM por timer, ADC, varredura de
teclas e display LCD em 4 bits.

## Estrutura

```
TecladoMusical/
├── teclado_musical.s   # código-fonte em assembly
├── teclado.uvprojx     # projeto do Keil uVision
├── teclado.uvoptx      # opções do projeto
└── RTE/                # startup e configuração do clock (CMSIS)
```

## O teclado

| Tecla | Função |
|---|---|
| SW1 / SW2 | oitava 1 / oitava 2 |
| SW3 / SW4 | timbre (duty) -5% / +5%, de 5% a 95%, começando em 50% |
| SW5 a SW11 e SW13 a SW17 | notas da oitava selecionada, tocando enquanto a tecla estiver pressionada |
| SW12 | extra: toca um arpejo de "House of the Rising Sun" |
| Potenciômetro | bend contínuo, de 0 até +1 tom |

O display LCD mostra a oitava e o timbre (`Oit:1 Timbre:50%`).

## Como funciona

O som é um **PWM por hardware**: o TIM3 gera a onda quadrada no canal 3, ligado ao buzzer (PB0), com o clock em 72 MHz.

- `f = 72 MHz / ((ARR + 1) × (PSC + 1))` e `duty = CCR3 / (ARR + 1)`
- `ARR = 99` fixo, então `CCR3` é o próprio duty em %
- a nota é escolhida pelo `PSC`: `PSC + 1 = 72 MHz / (100 × f)`, guardado em uma tabela (`tab_divisor`) da oitava 1. Na oitava 2 o divisor cai pela metade
- **bend:** o ADC lê o potenciômetro (PB1) e reduz o divisor em até 10,91%, o que sobe a frequência em 1 tom (`2^(2/12)`)
- o PWM só é reescrito quando o divisor muda, o que ignora o tremor do ADC
- o TIM2 (PSC = 5, 12 MHz) só mede tempo em milissegundos, para a música e o debounce

```mermaid
flowchart LR
    A["Configurações iniciais"] --> B["Atualiza LCD"]
    B --> C["Identifica tecla"]
    C --> D{"É nota?"}
    D -- "não" --> E["Atualiza oitava e timbre"]
    E --> B
    D -- "sim" --> F["Lê o potenciômetro (ADC)<br/>e toca a nota (PWM)"]
    F --> C
```

## Extra: música no SW12

A tabela `tab_musica` guarda `{tecla, oitava, duração}` e usa as mesmas sub-rotinas do teclado. A melodia é o arpejo dos
acordes Am, C, D, F, Am, E, Am e E de "House of the Rising Sun", em 6/8, a 117 BPM por tempo de 3/4. A música usa uma
"oitava 0" (metade da frequência da oitava 1) só dentro da própria tabela, e o teclado continua com as oitavas 1 e 2.

## Como executar

Requisitos: Keil uVision (MDK) com ARM Compiler 6, o pack `Keil.STM32F1xx_DFP` e um ST-Link.

```bash
git clone https://github.com/melfioree/TecladoMusical.git
```

1. Abra `teclado.uvprojx` no Keil. Os componentes CMSIS CORE e Device Startup já estão selecionados.
2. Compile com **F7** e grave na placa com **F8**.
3. Aperte o botão RESET da placa. O LCD mostra `Oit:1 Timbre:50%` e as teclas já tocam.

## Limitações

As frequências foram conferidas por cálculo, sem osciloscópio. A música é um arpejo simplificado dos acordes, sem a melodia
cantada. O som depende do buzzer da placa, que tem ressonância própria e pode soar áspero em alguns timbres.

## Créditos

Disciplina **ELTD13A** — Laboratório de Microcontroladores, UNIFEI (2026.2), ministrada pelo
Prof. **Gustavo Della Colletta**. <br>
Código sob licença MIT.

## Autoras

Debora Maria Rosa Siqueira ([@Debora-Siqueira](https://github.com/Debora-Siqueira)) <br>
Mel Cabral Fiore Brito ([@melfioree](https://github.com/melfioree)) 

Ambas em Engenharia de Computação, UNIFEI.

---

<a name="english-summary"></a>

## English summary

Final project for the Microcontrollers Lab course (ELTD13A, UNIFEI). A square-wave musical keyboard written in ARM Thumb-2
assembly for the PQDB-Blue_Pill board (STM32F103C8). Seventeen keys play notes in two octaves, two keys change the octave,
two change the duty cycle (timbre) in 5% steps, and a potentiometer bends the pitch up to one tone.

* The sound is a hardware PWM on TIM3 channel 3 at 72 MHz with a fixed `ARR = 99`, so the duty cycle is `CCR3` in percent and each note is set by the prescaler.
* The potentiometer is read by the ADC, and an LCD in 4-bit mode shows the octave and the timbre.
* An extra key (SW12) plays a simplified chord arpeggio of "House of the Rising Sun".

To run: open `teclado.uvprojx` in Keil uVision, build with F7 and flash with F8.
