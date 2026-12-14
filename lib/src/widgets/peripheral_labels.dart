/// Nomes em português dos tipos de periférico e dos campos deles. O que não
/// está aqui aparece com o nome que o `platform.yaml` usa.
library;

import 'package:material_ui/material_ui.dart';

/// Nome, ícone e o que faz, por tipo (ou pela chave, nos que não têm tipo).
const peripheralKinds = {
  'UART': ('UART (console)', Icons.terminal, 'Entrada e saída de texto.'),
  'CLINT': (
    'CLINT',
    Icons.timer_outlined,
    'Timer de máquina e interrupção de software.',
  ),
  'PLIC': (
    'PLIC',
    Icons.notifications_active_outlined,
    'Controlador das interrupções externas.',
  ),
  'leds': ('LEDs', Icons.lightbulb_outline, 'Saídas nos LEDs da placa.'),
  'switches': ('Chaves', Icons.toggle_on_outlined, 'Entradas das chaves.'),
  'keys': ('Botões', Icons.radio_button_checked, 'Entradas dos botões.'),
  'gpio': ('GPIO', Icons.settings_input_component, 'Pinos de uso geral.'),
  'seg_display': (
    'Display de 7 segmentos',
    Icons.pin_outlined,
    'Dígitos da placa.',
  ),
  'timer': ('Timer', Icons.timer_outlined, 'Temporizador.'),
  'ps2': ('PS/2', Icons.keyboard_outlined, 'Teclado ou mouse.'),
  'video': ('Vídeo', Icons.monitor, 'Saída de vídeo.'),
  'sd_native': ('Cartão SD', Icons.sd_card_outlined, 'SD no modo nativo.'),
  'sd_spi': ('Cartão SD (SPI)', Icons.sd_card_outlined, 'SD por SPI.'),
  'ir': (
    'Infravermelho',
    Icons.settings_remote_outlined,
    'Receptor de controle remoto.',
  ),
  'lcd': ('LCD', Icons.text_fields, 'Display de caracteres.'),
  'usb': ('USB', Icons.usb, 'Controlador USB da placa.'),
  'i2c': ('I²C', Icons.device_hub, 'Barramento I²C.'),
  'spi': ('SPI', Icons.device_hub, 'Barramento SPI.'),
  'uart': ('Serial (UART)', Icons.cable, 'Porta serial.'),
  'audio': ('Áudio', Icons.volume_up_outlined, 'Codec de áudio.'),
  'eth': ('Ethernet', Icons.lan_outlined, 'Rede com fio.'),
  'tv': ('Entrada de TV', Icons.tv, 'Decodificador de vídeo analógico.'),
  'adc': ('ADC', Icons.show_chart, 'Conversor analógico-digital.'),
  'adxl345': (
    'Acelerômetro',
    Icons.screen_rotation_outlined,
    'Acelerômetro ADXL345.',
  ),
  'hdmi': ('HDMI', Icons.monitor, 'Saída HDMI.'),
  'hdmi_tmds': ('HDMI (TMDS)', Icons.monitor, 'Saída HDMI direta.'),
  'hdmi_audio': ('Áudio HDMI', Icons.volume_up_outlined, 'Som pelo HDMI.'),
  'wifi': ('Wi-Fi', Icons.wifi, 'Módulo Wi-Fi.'),
  'mipi': ('Câmera MIPI', Icons.photo_camera_outlined, 'Entrada de câmera.'),
};

/// O nome que se sugere para um periférico novo de um tipo.
String suggestedName(String kind, Set<String> taken) {
  const names = {'uart': 'SERIAL', 'sd_spi': 'SD', 'sd_native': 'SD'};
  final base = names[kind] ?? kind.toUpperCase();
  var name = base;
  for (var i = 2; taken.contains(name); i++) {
    name = '${base}_$i';
  }
  return name;
}

const _fields = {
  'device': 'Dispositivo',
  'chip': 'Chip',
  'mode': 'Modo',
  'opt_flow_control': 'Controle de fluxo (RTS/CTS)',
  'baud_freq': 'Divisor de baud (numerador)',
  'baud_limit': 'Divisor de baud (limite)',
  'rx_fifo_depth': 'Fila de recepção (posições)',
  'tx_fifo_depth': 'Fila de envio (posições)',
  'fifo_depth': 'Fila (posições)',
  'filter_cycles': 'Filtro de ruído (ciclos)',
  'inhibit_cycles': 'Inibição (ciclos)',
  'timeout_cycles': 'Tempo limite (ciclos)',
  'init_timeout_cycles': 'Limite da inicialização (ciclos)',
  'packet_timeout_cycles': 'Limite do pacote (ciclos)',
  'init_sclk_hz': 'Relógio na inicialização (Hz)',
  'init_clk_hz': 'Relógio na inicialização (Hz)',
  'default_timeout': 'Tempo limite padrão',
  'input_sync_stages': 'Estágios de sincronismo da entrada',
  'tolerance_percent': 'Tolerância (%)',
  'glitch_us': 'Pulso ignorado (µs)',
  'timeout_us': 'Tempo limite (µs)',
  'raw_enable': 'Leitura crua',
  'active_low': 'Ativo em nível baixo',
  'opt_rw': 'Tem o pino RW',
  'auto_init': 'Inicializa sozinho',
  'setup_ns': 'Preparação (ns)',
  'pulse_ns': 'Pulso (ns)',
  'hold_ns': 'Retenção (ns)',
  'power_up_us': 'Espera ao ligar (µs)',
  'exec_us': 'Execução de comando (µs)',
  'exec_long_us': 'Execução longa (µs)',
  'busy_timeout_us': 'Limite de ocupado (µs)',
  'setup_cycles': 'Preparação (ciclos)',
  'pulse_cycles': 'Pulso (ciclos)',
  'recovery_cycles': 'Recuperação (ciclos)',
  'int_active_high': 'Interrupção ativa em nível alto',
  'int_active_low': 'Interrupção ativa em nível baixo',
  'scl_freq': 'Frequência do SCL (Hz)',
  'xck_freq': 'Relógio do codec (Hz)',
  'sample_rate': 'Taxa de amostragem (Hz)',
  'slot_bits': 'Bits por canal no barramento',
  'word_bits': 'Bits por amostra',
  'opt_tone': 'Gerador de tom',
  'tone_freq': 'Frequência do tom (Hz)',
  'tone_amp': 'Amplitude do tom',
  'autostart': 'Começa sozinho',
  'mclk_ratio': 'Razão do relógio mestre',
  'phy_addr': 'Endereço do PHY',
  'mdc_freq_hz': 'Frequência do MDC (Hz)',
  'poll_cycles': 'Intervalo de consulta (ciclos)',
  'shifted_txc': 'Relógio de envio deslocado',
  'tx_buffer_addr_bits': 'Bits do buffer de envio',
  'rx_buffer_addr_bits': 'Bits do buffer de recepção',
  'rx_fifo_addr_bits': 'Bits da fila de recepção',
  'sync_stages': 'Estágios de sincronismo',
  'reset_cycles': 'Duração do reset (ciclos)',
  'fb_width': 'Largura do framebuffer',
  'fb_height': 'Altura do framebuffer',
  'src_width': 'Largura da imagem de origem',
  'src_height': 'Altura da imagem de origem',
  'scale': 'Fator de ampliação',
  'pixel_format': 'Formato do pixel',
  'present_cycles': 'Ciclos de apresentação',
  'check_protection': 'Confere a proteção',
  'i2c_dev_addr': 'Endereço I²C do transmissor',
  'i2c_freq': 'Frequência do I²C (Hz)',
  'init_enable': 'Configura o transmissor',
  'init_auto_start': 'Configura ao ligar',
  'init_table': 'Tabela de configuração',
  'audio_init_table': 'Tabela de configuração do áudio',
  'sclk_hz': 'Relógio serial (Hz)',
  'channel_latency': 'Latência do canal',
  'convst_ns': 'Pulso de conversão (ns)',
  'conversion_ns': 'Conversão (ns)',
  'acquisition_ns': 'Aquisição (ns)',
  'scan_freq': 'Frequência de varredura (Hz)',
  'cs_count': 'Seletores de escravo (CS)',
  'word_width': 'Bits por palavra',
  'reset_sclk_hz': 'Relógio serial no reset (Hz)',
  'sample_hz': 'Amostras por segundo',
  'cs_high_ns': 'CS em repouso (ns)',
  'three_wire': 'SPI de três fios',
  'reset_pulse_ms': 'Pulso de reset (ms)',
  'spi_reset_sclk_hz': 'Relógio do SPI no reset (Hz)',
  'spi_rx_fifo_depth': 'Fila de recepção do SPI',
  'spi_tx_fifo_depth': 'Fila de envio do SPI',
  'uart_baud_freq': 'Divisor de baud da UART (numerador)',
  'uart_baud_limit': 'Divisor de baud da UART (limite)',
  'uart_rx_fifo_depth': 'Fila de recepção da UART',
  'uart_tx_fifo_depth': 'Fila de envio da UART',
  'run_at_reset': 'Liga o módulo no reset',
  'lanes': 'Vias de dados',
  'fb_line_bytes': 'Bytes por linha',
  'fb_lines': 'Linhas',
  'default_dt': 'Tipo de dado padrão',
};

/// O prefixo com que o Tools ainda devolve uma opção de periférico.
final _previousOption = RegExp('^has_');

/// O nome legível de um campo de um tipo, com o prefixo `opt_` ou `has_`.
String fieldLabel(String name) =>
    _fields[name.replaceFirst(_previousOption, 'opt_')] ?? name;

/// O nome legível do tipo.
String kindLabel(String kind) => peripheralKinds[kind]?.$1 ?? kind;
