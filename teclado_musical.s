; ELTD13A - laboratorio de microcontroladores - UNIFEI
; Projeto avaliativo: teclado musical
; integrantes:
;   Mel Cabral Fiore Brito - 2024006934
;   Debora Maria Rosa Siqueira - 2024010329
; SW1/SW2: oitava 1/2, SW3/SW4: duty -/+5%, SW12: musica House of the Rising Sun
; demais teclas: notas da tabela 1 (tocam enquanto pressionadas)
; potenciometro (PB1/ADC9): bend de 0 a +1 tom; LCD: oitava e timbre
;
; som: PWM no TIM3 canal 3 (PB0)
;   f = 72 MHz / ((ARR+1) x (PSC+1)), duty = CCR3 / (ARR+1)
;   ARR = 99 fixo, CCR3 = duty (%), PSC+1 = 72e6 / (100 x f)
; TIM2 (PSC = 5, 12 MHz) so mede tempo em ms

;clock dos perifericos
RCC_CFGR    EQU 0x40021000+0x04
RCC_APB2ENR EQU 0x40021000+0x18
RCC_APB1ENR EQU 0x40021000+0x1C

;AFIO
AFIO_MAPR   EQU 0x40010000+0x04
JTAG_GPIO   EQU 0x02000000          ;libera PB3, PB4 e PA15 (so SWD fica ativo)

;registros do TIM2
TIM2_CR1    EQU 0x40000000
TIM2_SR     EQU 0x40000000+0x10
TIM2_EGR    EQU 0x40000000+0x14
TIM2_PSC    EQU 0x40000000+0x28
TIM2_ARR    EQU 0x40000000+0x2C

;registros do TIM3 (PWM do buzzer em PB0 = canal 3)
TIM3_CR1    EQU 0x40000400
TIM3_EGR    EQU 0x40000400+0x14
TIM3_CCMR2  EQU 0x40000400+0x1C
TIM3_CCER   EQU 0x40000400+0x20
TIM3_PSC    EQU 0x40000400+0x28
TIM3_ARR    EQU 0x40000400+0x2C
TIM3_CCR3   EQU 0x40000400+0x3C

;registros do ADC1
ADC1_CR2    EQU 0x40012400+0x08
ADC1_SMPR2  EQU 0x40012400+0x10
ADC1_SQR1   EQU 0x40012400+0x2C
ADC1_SQR3   EQU 0x40012400+0x34
ADC1_DR     EQU 0x40012400+0x4C

;registros das GPIOs
GPIOA_CRL   EQU 0x40010800
GPIOA_CRH   EQU 0x40010800+0x04
GPIOA_IDR   EQU 0x40010800+0x08
GPIOA_ODR   EQU 0x40010800+0x0C
GPIOB_CRL   EQU 0x40010C00
GPIOB_CRH   EQU 0x40010C00+0x04
GPIOB_IDR   EQU 0x40010C00+0x08
GPIOC_CRH   EQU 0x40011000+0x04
GPIOC_IDR   EQU 0x40011000+0x08

;controle do LCD
LCD_EN      EQU 0x1000              ;PA12
LCD_RS      EQU 0x8000              ;PA15

;mascaras de configuracao
hab_clocks  EQU 0x21D               ;afioen(0)+iopaen(2)+iopben(3)+iopcen(4)+adc1en(9)
ADCPRE_6    EQU 0x8000              ;RCC_CFGR bits 15:14 = 10 -> ADCCLK = 72/6 = 12 MHz
ADCPRE_MSK  EQU 0xC000

;constantes do teclado
PSC_TEMPO   EQU 5                   ;TIM2: 72 MHz / (5+1) = 12 MHz (base de tempo em ms)
ARR_PWM     EQU 99                  ;TIM3: ARR+1 = 100 -> CCR3 = duty em %
TICKS_MS    EQU 12000               ;ticks do TIM2 em 1 ms
NUM_TECLAS  EQU 17
OITAVA_INI  EQU 1
DUTY_INI    EQU 50                  ;timbre inicial (%)
DUTY_MIN    EQU 5
DUTY_MAX    EQU 95
DUTY_PASSO  EQU 5
BEND_K      EQU 1091                ;(1 - 2^(-2/12)) * 10000: +1 tom reduz o divisor em 10,91%
LCD_ATRASO  EQU 20000               ;~1 ms por chamada de delay a 72 MHz
DEBOUNCE_MS EQU 20

;musica (SW12)
TEMPO       EQU 256                 ;duracao (ms) de 1 unidade de tempo da musica
SEPARA      EQU 20                  ;silencio (ms) entre notas da musica

        EXPORT __main
        AREA    teclado_musical, CODE, READONLY
        THUMB


; configuracoes iniciais
__main
;habilita AFIO, GPIOA, GPIOB, GPIOC e ADC1
        LDR     R1,=RCC_APB2ENR
        LDR     R0,[R1]
        LDR     R2,=hab_clocks
        ORR     R0,R0,R2
        STR     R0,[R1]

;habilita TIM2 e TIM3 (TIM2EN = bit 0, TIM3EN = bit 1)
        LDR     R1,=RCC_APB1ENR
        LDR     R0,[R1]
        ORR     R0,R0,#0x03
        STR     R0,[R1]

;JTAG -> GPIO (PB3, PB4 e PA15 sao usados por teclas e LCD)
        LDR     R1,=AFIO_MAPR
        LDR     R0,=JTAG_GPIO
        STR     R0,[R1]

;GPIOA: PA0-PA2 LEDs, PA5/PA6/PA8/PA11 dados do LCD, PA12 EN, PA15 RS (saidas)
;       PA3, PA4, PA7 teclas 8, 9, 14 (entradas)
        LDR     R1,=GPIOA_CRL
        LDR     R0,=0x43344333
        STR     R0,[R1]
        LDR     R1,=GPIOA_CRH
        LDR     R0,=0x34433443
        STR     R0,[R1]

; GPIOB: PB0 saida alternativa (TIM3_CH3, buzzer), PB1 analogica (potenciometro),
;       demais entradas (teclas)
        LDR     R1,=GPIOB_CRL
        LDR     R0,=0x4444440A
        STR     R0,[R1]
        LDR     R1,=GPIOB_CRH
        LDR     R0,=0x44444444
        STR     R0,[R1]

;GPIOC: PC13, PC14, PC15 entradas (teclas 17, 16, 15)
        LDR     R1,=GPIOC_CRH
        LDR     R0,=0x44444444
        STR     R0,[R1]

        BL      adc_init
        BL      tim2_init
        BL      tim3_init

;registradores fixos usados no programa todo
        MOV     R10,#OITAVA_INI     ;R10 = oitava selecionada
        MOV     R11,#DUTY_INI       ;R11 = timbre (duty em %)
        MOV     R9,#0               ;R9 = ultimo divisor enviado ao TIM3 (0 = mudo)

        BL      lcd_init
        BL      atualiza_lcd

; laco principal (fluxograma do roteiro)
teclado
        BL      tecla_id            ;R0 = tecla (0 = nenhuma)
        CMP     R0,#0
        BEQ     silencio
        CMP     R0,#4
        BLS     controle            ;teclas 1 a 4: oitava e timbre
        CMP     R0,#12
        BEQ     musica              ;tecla 12: extra

;e nota: ajusta o PWM e volta a ler as teclas
        MOV     R7,R0
        BL      periodo_cfg         ;R4 = divisor (PSC+1) da nota na oitava atual
        BL      aplica_bend         ;R4 = divisor com o bend do potenciometro
        SUBS    R0,R4,R9            ;so atualiza o PWM se o divisor mudou
        IT      MI                  ;(diferenca >= 2: ignora o tremor do ADC)
        RSBMI   R0,R0,#0
        CMP     R0,#2
        BLO     teclado
        BL      toca_nota           ;PWM da nota (continua ate mudar)
        MOV     R9,R4
        B       teclado

silencio
        CMP     R9,#0
        BEQ     teclado             ;ja esta mudo
        BL      silencia
        MOV     R9,#0
        B       teclado

controle
        BL      silencia
        BL      atualiza_escala_timbre
        BL      atualiza_lcd
        BL      espera_soltar       ;uma acao por toque
        MOV     R9,#0
        B       teclado

musica
        BL      toca_musica
        BL      espera_soltar
        MOV     R9,#0
        B       teclado
        LTORG               ;pool de constantes

; tim2_init: base de tempo de 1 ms (12 MHz)
tim2_init
        PUSH    {R0,R1}
        LDR     R1,=TIM2_PSC
        MOV     R0,#PSC_TEMPO
        STR     R0,[R1]
        LDR     R1,=TIM2_ARR
        LDR     R0,=TICKS_MS-1
        STR     R0,[R1]
        LDR     R1,=TIM2_EGR        ;UG: carrega o prescaler e zera o contador
        MOV     R0,#0x01
        STR     R0,[R1]
        LDR     R1,=TIM2_SR         ;limpa UIF
        MOV     R0,#0x00
        STR     R0,[R1]
        LDR     R1,=TIM2_CR1        ;CEN = 1 (ARPE = 0: novo ARR vale na hora)
        MOV     R0,#0x01
        STR     R0,[R1]
        POP     {R0,R1}
        BX      LR

; tim3_init: PWM modo 1 no canal 3 (PB0), ARR = 99, CCR3 = 0 (mudo)
tim3_init
        PUSH    {R0,R1}
        LDR     R1,=TIM3_ARR
        MOV     R0,#ARR_PWM
        STR     R0,[R1]
        LDR     R1,=TIM3_CCR3
        MOV     R0,#0               ;duty 0 = silencio
        STR     R0,[R1]
        LDR     R1,=TIM3_CCMR2      ;OC3M = 110 (PWM modo 1), OC3PE = 1
        MOV     R0,#0x68
        STR     R0,[R1]
        LDR     R1,=TIM3_CCER       ;CC3E = 1: liga a saida do canal 3
        LDR     R0,=0x100
        STR     R0,[R1]
        LDR     R1,=TIM3_EGR        ;UG: carrega os registradores
        MOV     R0,#0x01
        STR     R0,[R1]
        LDR     R1,=TIM3_CR1        ;CEN = 1
        MOV     R0,#0x01
        STR     R0,[R1]
        POP     {R0,R1}
        BX      LR

; adc_init: ADC1 canal 9 (PB1), conversao continua (le ADC1_DR)
adc_init
        PUSH    {R0,R1,LR}
        ;ADCCLK = PCLK2/6 = 12 MHz (maximo permitido: 14 MHz)
        LDR     R1,=RCC_CFGR
        LDR     R0,[R1]
        BIC     R0,R0,#ADCPRE_MSK
        ORR     R0,R0,#ADCPRE_6
        STR     R0,[R1]

        ;tempo de amostragem do canal 9 = 239,5 ciclos (SMP9 = 111)
        LDR     R1,=ADC1_SMPR2
        LDR     R0,=0x38000000
        STR     R0,[R1]
        ;1 conversao na sequencia (L = 0), primeira conversao = canal 9
        LDR     R1,=ADC1_SQR1
        MOV     R0,#0
        STR     R0,[R1]
        LDR     R1,=ADC1_SQR3
        MOV     R0,#9
        STR     R0,[R1]

        ;liga o ADC (ADON) em modo continuo (CONT)
        LDR     R1,=ADC1_CR2
        MOV     R0,#0x03
        STR     R0,[R1]
        BL      delay               ;tempo de estabilizacao

        ;calibracao (CAL = bit 2), espera terminar
        MOV     R0,#0x07
        STR     R0,[R1]
adc_cal
        LDR     R0,[R1]
        TST     R0,#0x04
        BNE     adc_cal

        ;ADON = 1 de novo (sem mudar outros bits) -> inicia as conversoes
        MOV     R0,#0x03
        STR     R0,[R1]
        POP     {R0,R1,PC}
        LTORG               ;pool de constantes

; tecla_id: devolve em R0 a tecla pressionada (1 a 17) ou 0
;   varre tab_teclas; com mais de uma tecla vale a de menor numero
tecla_id
        PUSH    {R1-R3}
        LDR     R1,=tab_teclas
        MOV     R0,#1               ;comeca na tecla 1
id_loop
        LDR     R2,[R1],#4          ;endereco do IDR da porta
        LDR     R3,[R1],#4          ;posicao do bit da tecla
        LDR     R2,[R2]             ;le a porta
        LSR     R2,R2,R3            ;bit da tecla vai para a posicao 0
        TST     R2,#0x01
        BEQ     id_fim              ;bit = 0 -> tecla pressionada
        ADD     R0,R0,#1
        CMP     R0,#NUM_TECLAS+1
        BNE     id_loop
        MOV     R0,#0               ;nenhuma tecla
id_fim
        POP     {R1-R3}
        BX      LR

; espera_soltar: espera soltar as teclas e o debounce
espera_soltar
        PUSH    {R0,R1,LR}
        BL      silencia            ;buzzer desligado
es_loop
        BL      tecla_id
        CMP     R0,#0
        BNE     es_loop
        MOV     R1,#DEBOUNCE_MS
es_deb
        BL      delay
        SUBS    R1,R1,#1
        BNE     es_deb
        POP     {R0,R1,PC}

; atualiza_escala_timbre: R0 = tecla (1 a 4); altera R10 (oitava) ou R11 (duty)
atualiza_escala_timbre
        CMP     R0,#1
        BNE     aet_sw2
        MOV     R10,#1              ;SW1: oitava 1
        B       aet_fim
aet_sw2
        CMP     R0,#2
        BNE     aet_sw3
        MOV     R10,#2              ;SW2: oitava 2
        B       aet_fim
aet_sw3
        CMP     R0,#3
        BNE     aet_sw4
        CMP     R11,#DUTY_MIN       ;SW3: duty -5%
        BLS     aet_fim
        SUB     R11,R11,#DUTY_PASSO
        B       aet_fim
aet_sw4
        CMP     R11,#DUTY_MAX       ;SW4: duty +5%
        BHS     aet_fim
        ADD     R11,R11,#DUTY_PASSO
aet_fim
        BX      LR

; periodo_cfg: R7 = tecla, R10 = oitava (0 so na musica) -> R4 = divisor (PSC+1)
;   a tabela e da oitava 1; oitava 2 = metade do divisor
periodo_cfg
        PUSH    {R0,R1}
        LDR     R0,=tab_divisor
        LSL     R1,R7,#1            ;indice * 2 (cada entrada = 1 halfword)
        LDRH    R4,[R0,R1]
        CMP     R10,#0
        BNE     pc_oit
        LSL     R4,R4,#1            ;oitava 0 (so na musica): metade da frequencia
        B       pc_fim
pc_oit
        SUB     R1,R10,#1           ;oitava 1 -> desloca 0, oitava 2 -> 1
        LSR     R4,R4,R1
pc_fim
        POP     {R0,R1}
        BX      LR

; aplica_bend: R4 = divisor, reduzido em ate 10,91% (+1 tom) pelo potenciometro
;   R4 = R4 - ((R4 * adc / 4096) * 1091 / 10000)
aplica_bend
        PUSH    {R0-R2}
        LDR     R0,=ADC1_DR
        LDR     R1,[R0]
        LDR     R2,=0x0FFF
        AND     R1,R1,R2            ;R1 = adc (0 a 4095)
        MUL     R1,R1,R4            ;adc * divisor
        LSR     R1,R1,#12           ;/ 4096
        LDR     R2,=BEND_K
        MUL     R1,R1,R2
        LDR     R2,=10000
        UDIV    R1,R1,R2            ;reducao do divisor
        SUB     R4,R4,R1
        POP     {R0-R2}
        BX      LR
        LTORG               ;pool de constantes

; toca_nota: R4 = divisor (PSC+1), R11 = duty -> liga o PWM da nota
toca_nota
        PUSH    {R0,R1}
        LDR     R0,=TIM3_PSC
        SUB     R1,R4,#1
        STR     R1,[R0]             ;PSC = divisor - 1
        LDR     R0,=TIM3_CCR3
        STR     R11,[R0]            ;CCR3 = duty
        POP     {R0,R1}
        BX      LR

; silencia: duty 0 (saida em nivel baixo)
silencia
        PUSH    {R0,R1}
        LDR     R0,=TIM3_CCR3
        MOV     R1,#0
        STR     R1,[R0]
        POP     {R0,R1}
        BX      LR

; espera_timer: espera o UIF do TIM2 e limpa a flag
espera_timer
        PUSH    {R0,R1}
        LDR     R0,=TIM2_SR
et_loop
        LDR     R1,[R0]
        TST     R1,#0x01
        BEQ     et_loop             ;aguarda UIF
        MOV     R1,#0x00
        STR     R1,[R0]             ;limpa UIF
        POP     {R0,R1}
        BX      LR
        LTORG               ;pool de constantes

; espera_ms: espera R0 milissegundos (usa o TIM2)
espera_ms
        PUSH    {R0-R2,LR}
        LDR     R1,=TIM2_ARR
        LDR     R2,=TICKS_MS-1
pm_loop
        BL      espera_timer
        STR     R2,[R1]             ;proximo intervalo = 1 ms
        SUBS    R0,R0,#1
        BNE     pm_loop
        POP     {R0-R2,PC}

; toca_musica (SW12): percorre tab_musica {tecla, oitava, duracao em ms}
;   tecla 0 = pausa; duracao 0 = fim; R10 e restaurado no final
toca_musica
        PUSH    {R0-R2,R4,R7,R10,LR}
        LDR     R1,=tab_musica
tm_loop
        LDR     R7,[R1],#4          ;tecla
        LDR     R10,[R1],#4         ;oitava
        LDR     R2,[R1],#4          ;duracao (ms)
        CMP     R2,#0
        BEQ     tm_fim
        CMP     R7,#0
        BEQ     tm_pausa

        BL      periodo_cfg         ;R4 = divisor da nota
        BL      toca_nota
        SUB     R0,R2,#SEPARA       ;tempo soando
        BL      espera_ms
        BL      silencia
        MOV     R0,#SEPARA          ;pequeno silencio entre notas
        BL      espera_ms
        B       tm_loop

tm_pausa
        BL      silencia
        MOV     R0,R2
        BL      espera_ms
        B       tm_loop

tm_fim
        BL      silencia
        POP     {R0-R2,R4,R7,R10,PC}
        LTORG               ;pool de constantes

; atualiza_lcd: escreve "Oit:N Timbre:NN%" na linha 1
atualiza_lcd
        PUSH    {R0-R4,LR}
        MOV     R4,#0x80            ;linha 1, coluna 0
        BL      lcd_command
        LDR     R0,=txt_oitava
        BL      lcd_string
        ADD     R4,R10,#'0'         ;oitava em ASCII
        BL      lcd_data

        LDR     R0,=txt_timbre
        BL      lcd_string
        MOV     R1,#10
        UDIV    R2,R11,R1           ;R2 = dezena
        MLS     R3,R2,R1,R11        ;R3 = unidade (R11 - dezena*10)
        MOV     R4,#' '
        CMP     R2,#0
        BEQ     al_dez              ;sem zero a esquerda
        ADD     R4,R2,#'0'
al_dez
        BL      lcd_data
        ADD     R4,R3,#'0'
        BL      lcd_data
        MOV     R4,#'%'
        BL      lcd_data
        POP     {R0-R4,PC}

; lcd_string: envia o texto apontado por R0 (termina em 0)
lcd_string
        PUSH    {R0,R4,LR}
ls_loop
        LDRB    R4,[R0],#1
        CMP     R4,#0
        BEQ     ls_fim
        BL      lcd_data
        B       ls_loop
ls_fim
        POP     {R0,R4,PC}

; lcd_command: envia comando em R4 (RS=0)
; lcd_data   : envia dado em R4    (RS=1)
lcd_command
        PUSH    {R11,LR}
        MOV     R11,#0
        BL      lcd_send
        POP     {R11,PC}

lcd_data
        PUSH    {R11,LR}
        LDR     R11,=LCD_RS
        BL      lcd_send
        POP     {R11,PC}

;envia o byte de R4 em dois nibbles (R11 = nivel de RS)
lcd_send
        PUSH    {R4,R5,LR}
        LSR     R5,R4,#4            ;nibble alto
        BL      send_nibble
        AND     R5,R4,#0x0F         ;nibble baixo
        BL      send_nibble
        POP     {R4,R5,PC}

;envia o nibble de R5 (R11 = RS) com pulso em EN
;D7=PA11, D6=PA5, D5=PA6, D4=PA8
send_nibble
        PUSH    {R7,R8,R10,LR}
        AND     R7,R5,#0x08         ;bit 3 -> PA11
        LSL     R10,R7,#8
        AND     R7,R5,#0x04         ;bit 2 -> PA5
        LSL     R7,R7,#3
        ORR     R10,R10,R7
        AND     R7,R5,#0x02         ;bit 1 -> PA6
        LSL     R7,R7,#5
        ORR     R10,R10,R7
        AND     R7,R5,#0x01         ;bit 0 -> PA8
        LSL     R7,R7,#8
        ORR     R10,R10,R7
        ORR     R10,R10,R11         ;RS
        LDR     R8,=GPIOA_ODR
        STR     R10,[R8]            ;EN=0
        BL      delay
        ORR     R10,R10,#LCD_EN
        STR     R10,[R8]            ;EN=1
        BL      delay
        BIC     R10,R10,#LCD_EN
        STR     R10,[R8]            ;EN=0
        BL      delay
        POP     {R7,R8,R10,PC}

lcd_init
        PUSH    {R1,R4,LR}
        MOV     R1,#50              ;espera ~50 ms o LCD ligar
li_espera
        BL      delay
        SUBS    R1,R1,#1
        BNE     li_espera
        MOV     R4,#0x33
        BL      lcd_command
        MOV     R4,#0x32
        BL      lcd_command
        MOV     R4,#0x28            ;4 bits, 2 linhas
        BL      lcd_command
        MOV     R4,#0x0C            ;display ligado, sem cursor
        BL      lcd_command
        MOV     R4,#0x01            ;limpa
        BL      lcd_command
        BL      delay
        BL      delay
        MOV     R4,#0x06
        BL      lcd_command
        POP     {R1,R4,PC}

;delay (~1 ms com clock de 72 MHz)
delay
        PUSH    {R0,R1,LR}
        LDR     R0,=1
d_L1
        LDR     R1,=LCD_ATRASO
d_L2
        SUBS    R1,R1,#1
        BNE     d_L2
        SUBS    R0,R0,#1
        BNE     d_L1
        POP     {R0,R1,PC}
        LTORG               ;pool de constantes

; tab_divisor: divisor (PSC+1) da oitava 1 por tecla
;   divisor = round(72e6 / (100 x f)), f da tabela 1; sem nota = 0
        ALIGN   2
tab_divisor
        DCW     0,0,0,0,0           ;teclas 0 a 4
        DCW     2752                ;tecla  5  C  (261,63 Hz)
        DCW     2452                ;tecla  6  D  (293,66 Hz)
        DCW     2184                ;tecla  7  E  (329,63 Hz)
        DCW     2062                ;tecla  8  F  (349,23 Hz)
        DCW     1837                ;tecla  9  G  (391,99 Hz)
        DCW     1636                ;tecla 10  A  (440,00 Hz)
        DCW     1458                ;tecla 11  B  (493,88 Hz)
        DCW     0                   ;tecla 12  (sem nota)
        DCW     2598                ;tecla 13  C# (277,18 Hz)
        DCW     2314                ;tecla 14  D# (311,13 Hz)
        DCW     1946                ;tecla 15  F# (369,99 Hz)
        DCW     1734                ;tecla 16  G# (415,30 Hz)
        DCW     1545                ;tecla 17  A# (466,16 Hz)

; tab_teclas: {endereco do IDR, posicao do bit} de cada tecla (esquematico)
        ALIGN   4
tab_teclas
        DCD     GPIOB_IDR, 12       ;tecla  1  PB12
        DCD     GPIOB_IDR, 13       ;tecla  2  PB13
        DCD     GPIOB_IDR, 14       ;tecla  3  PB14
        DCD     GPIOB_IDR, 15       ;tecla  4  PB15
        DCD     GPIOB_IDR, 5        ;tecla  5  PB5
        DCD     GPIOB_IDR, 4        ;tecla  6  PB4
        DCD     GPIOB_IDR, 3        ;tecla  7  PB3
        DCD     GPIOA_IDR, 3        ;tecla  8  PA3
        DCD     GPIOA_IDR, 4        ;tecla  9  PA4
        DCD     GPIOB_IDR, 8        ;tecla 10  PB8
        DCD     GPIOB_IDR, 9        ;tecla 11  PB9
        DCD     GPIOB_IDR, 11       ;tecla 12  PB11
        DCD     GPIOB_IDR, 10       ;tecla 13  PB10
        DCD     GPIOA_IDR, 7        ;tecla 14  PA7
        DCD     GPIOC_IDR, 15       ;tecla 15  PC15
        DCD     GPIOC_IDR, 14       ;tecla 16  PC14
        DCD     GPIOC_IDR, 13       ;tecla 17  PC13

; tab_musica: arpejo de "House of the Rising Sun" (The Animals)
;   acordes por compasso: Am C D F Am E Am E (6/8, 6 colcheias por compasso)
;   TEMPO = 1 colcheia (~256 ms, 117 BPM); oitava 0 = C3 a B3, so na musica
;   formato {tecla, oitava, duracao}; tecla 0 = pausa; duracao 0 = fim
;   C=5 C#=13 D=6 D#=14 E=7 F=8 F#=15 G=9 G#=16 A=10 A#=17 B=11
        ALIGN   4
tab_musica
        ;compasso de Am
        DCD     10, 0, TEMPO          ;A3
        DCD     7 , 1, TEMPO          ;E4
        DCD     10, 1, TEMPO          ;A4
        DCD     5 , 2, TEMPO          ;C5
        DCD     10, 1, TEMPO          ;A4
        DCD     7 , 1, TEMPO          ;E4
        ;compasso de C
        DCD     5 , 1, TEMPO          ;C4
        DCD     7 , 1, TEMPO          ;E4
        DCD     9 , 1, TEMPO          ;G4
        DCD     5 , 2, TEMPO          ;C5
        DCD     9 , 1, TEMPO          ;G4
        DCD     7 , 1, TEMPO          ;E4
        ;compasso de D
        DCD     6 , 1, TEMPO          ;D4
        DCD     10, 1, TEMPO          ;A4
        DCD     6 , 2, TEMPO          ;D5
        DCD     15, 2, TEMPO          ;F#5
        DCD     6 , 2, TEMPO          ;D5
        DCD     10, 1, TEMPO          ;A4
        ;compasso de F
        DCD     8 , 1, TEMPO          ;F4
        DCD     10, 1, TEMPO          ;A4
        DCD     5 , 2, TEMPO          ;C5
        DCD     8 , 2, TEMPO          ;F5
        DCD     5 , 2, TEMPO          ;C5
        DCD     10, 1, TEMPO          ;A4
        ;compasso de Am
        DCD     10, 0, TEMPO          ;A3
        DCD     7 , 1, TEMPO          ;E4
        DCD     10, 1, TEMPO          ;A4
        DCD     5 , 2, TEMPO          ;C5
        DCD     10, 1, TEMPO          ;A4
        DCD     7 , 1, TEMPO          ;E4
        ;compasso de E
        DCD     7 , 0, TEMPO          ;E3
        DCD     11, 0, TEMPO          ;B3
        DCD     7 , 1, TEMPO          ;E4
        DCD     16, 1, TEMPO          ;G#4
        DCD     7 , 1, TEMPO          ;E4
        DCD     11, 0, TEMPO          ;B3
        ;compasso de Am
        DCD     10, 0, TEMPO          ;A3
        DCD     7 , 1, TEMPO          ;E4
        DCD     10, 1, TEMPO          ;A4
        DCD     5 , 2, TEMPO          ;C5
        DCD     10, 1, TEMPO          ;A4
        DCD     7 , 1, TEMPO          ;E4
        ;compasso de E
        DCD     7 , 0, TEMPO          ;E3
        DCD     11, 0, TEMPO          ;B3
        DCD     7 , 1, TEMPO          ;E4
        DCD     16, 1, TEMPO          ;G#4
        DCD     7 , 1, TEMPO          ;E4
        DCD     11, 0, TEMPO          ;B3
        ;nota final
        DCD     10, 0, 6*TEMPO       ;A3
        DCD     0,  1, 0                ;fim

;textos do LCD
txt_oitava
        DCB     "Oit:",0
txt_timbre
        DCB     " Timbre:",0
        ALIGN

        END
