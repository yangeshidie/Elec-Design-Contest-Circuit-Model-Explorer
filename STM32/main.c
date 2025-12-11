/* USER CODE BEGIN Header */
/**
  ******************************************************************************
  * @file           : main.c
  * @brief          : Main program body for Sweep Frequency Generator (SPI-DMA)
  ******************************************************************************
  * @attention
  *
  * This version uses DMA for SPI transmissions to avoid blocking in timer ISR.
  *  - SPI via DMA: HAL_SPI_Transmit_DMA
  *  - DMA Init: MX_DMA_Init()
  *  - SPI Tx Complete callback to clear state if needed
  ******************************************************************************
  */
/* USER CODE END Header */
/* Includes ------------------------------------------------------------------*/
#include "main.h"

/* Private includes ----------------------------------------------------------*/
/* USER CODE BEGIN Includes */
#include "string.h"
/* USER CODE END Includes */

/* Private typedef -----------------------------------------------------------*/
/* USER CODE BEGIN PTD */

/* USER CODE END PTD */

/* Private define ------------------------------------------------------------*/
/* USER CODE BEGIN PD */
// 根据 sine_wave_generator.v 中的 case 语句定义
#define FPGA_CMD_SET_FREQUENCY  0x01
#define FPGA_CMD_SET_AMPLITUDE  0x02
#define FPGA_CMD_SET_PHASE      0x03
#define FPGA_CMD_START_LEARNING 0x05
/* USER CODE END PD */

/* Private macro -------------------------------------------------------------*/
/* USER CODE BEGIN PM */

/* USER CODE END PM */

/* Private variables ---------------------------------------------------------*/
SPI_HandleTypeDef hspi1;
DMA_HandleTypeDef hdma_spi1_tx;



UART_HandleTypeDef huart1;

/* USER CODE BEGIN PV */
// --- 全局模式和状态变量 ---
volatile uint8_t g_Current_Mode = 0;  // 当前工作模式
volatile uint8_t g_Previous_Mode = 0; // 上一个工作模式，用于检测模式切换

// --- 从串口屏接收的参数 ---
// 模式0: 固定频率，最大幅度
volatile uint16_t g_Freq_2_Recieve = 10; // 示例默认值: 1kHz (HMI发送10，实际频率10*100=1000Hz)

// 模式1: 固定频率，可调幅度
volatile uint32_t g_Freq_3_4_Recieve = 10000; // 示例默认值: 10kHz
volatile float g_Amplitude_3_4_Recieve_V = 1.5f; // 示例默认值: 1.5V

// --- UART 接收相关 ---
#define UART_RX_BUFFER_SIZE 9
uint8_t g_uart_rx_buffer[UART_RX_BUFFER_SIZE];
volatile uint8_t g_spi_is_busy = 0; // SPI DMA传输状态标志

/* USER CODE END PV */

/* Private function prototypes -----------------------------------------------*/
void SystemClock_Config(void);
static void MX_GPIO_Init(void);
static void MX_DMA_Init(void);
static void MX_SPI1_Init(void);
static void MX_USART1_UART_Init(void);

/* USER CODE BEGIN PFP */
void FPGA_Write_DMA(uint8_t cmd, uint32_t data);
int16_t Calculate_FPGA_Input_Amplitude_Command(float target_voltage_v, float frequency_hz);

/* USER CODE END PFP */

/* Private user code ---------------------------------------------------------*/
/* USER CODE BEGIN 0 */
/* USER CODE END 0 */

/**
  * @brief  The application entry point.
  * @retval int
  */
int main(void)
{
  /* USER CODE BEGIN 1 */

  /* USER CODE END 1 */

  /* MCU Configuration--------------------------------------------------------*/

  /* Reset of all peripherals, Initializes the Flash interface and the Systick. */
  HAL_Init();

  /* USER CODE BEGIN Init */

  /* USER CODE END Init */

  /* Configure the system clock */
  SystemClock_Config();

  /* USER CODE BEGIN SysInit */

  /* USER CODE END SysInit */

  /* Initialize all configured peripherals */
  MX_GPIO_Init();
  MX_DMA_Init();
  MX_SPI1_Init();
  MX_USART1_UART_Init();

  /* USER CODE BEGIN 2 */
  // 启动UART1中断接收，指定缓冲区和期望接收的字节数
  HAL_UART_Receive_IT(&huart1, g_uart_rx_buffer, UART_RX_BUFFER_SIZE);
  /* USER CODE END 2 */

  /* Infinite loop */
  /* USER CODE BEGIN WHILE */
  while (1)
  {
      // Check for mode change
      if (g_Current_Mode != g_Previous_Mode)
      {
          // Stop previous mode's operations
          switch (g_Previous_Mode)
          {
              case 2: // If previously in Sweep mode, stop it
                  // Stop_Sweep(); // Removed
                  break;
              // Add other cleanup for previous modes if necessary
              default:
                  break;
          }
          // Update previous mode
          g_Previous_Mode = g_Current_Mode;
      }

      // Execute current mode's logic
      switch (g_Current_Mode)
      {
          case 0: // Mode 0: Requirement (2) - Fixed frequency, max amplitude
          {
              uint32_t freq_to_send = g_Freq_2_Recieve * 100; // Value from HMI * 100
              int16_t amp_cmd = Calculate_FPGA_Input_Amplitude_Command(5.0f, (float)freq_to_send); // Target 3V output

              // CORRECT ORDER: Send parameters first, then the frequency command to trigger update.
              FPGA_Write_DMA(FPGA_CMD_SET_AMPLITUDE, (uint32_t)amp_cmd);
              FPGA_Write_DMA(FPGA_CMD_SET_FREQUENCY, freq_to_send);

              HAL_Delay(100); // Update every 100ms
              break;
          }
          case 1: // Mode 1: Requirement (3)(4) - Fixed frequency, desired output amplitude
          {
              // g_Freq_3_4_Recieve is now updated from a 16-bit value.
              // It's safely assigned to the uint32_t, so we can use it directly.
              uint32_t freq_to_send = g_Freq_3_4_Recieve;
              int16_t amp_cmd = Calculate_FPGA_Input_Amplitude_Command(g_Amplitude_3_4_Recieve_V, (float)freq_to_send);

              // CORRECT ORDER: Send parameters first, then the frequency command to trigger update.
              FPGA_Write_DMA(FPGA_CMD_SET_AMPLITUDE, (uint32_t)amp_cmd);
              FPGA_Write_DMA(FPGA_CMD_SET_FREQUENCY, freq_to_send);

              HAL_Delay(100); // Update every 100ms
              break;
          }
          case 2: // Mode 2: Learning Mode
              // Send command to FPGA to start learning (LMS_Control = 3)
              FPGA_Write_DMA(FPGA_CMD_START_LEARNING, 0);
              HAL_Delay(1000); // Wait for learning to complete (or just send once)
              break;
          default:
              // Handle unknown mode or idle state
              HAL_Delay(100);
              break;
      }
    /* USER CODE END WHILE */

    /* USER CODE BEGIN 3 */
  }
  /* USER CODE END 3 */
}

/**
  * @brief System Clock Configuration
  * @retval None
  */
void SystemClock_Config(void)
{
  RCC_OscInitTypeDef RCC_OscInitStruct = {0};
  RCC_ClkInitTypeDef RCC_ClkInitStruct = {0};

  /** Initializes the RCC Oscillators according to the specified parameters
  * in the RCC_OscInitTypeDef structure.
  */
  RCC_OscInitStruct.OscillatorType = RCC_OSCILLATORTYPE_HSE;
  RCC_OscInitStruct.HSEState = RCC_HSE_ON;
  RCC_OscInitStruct.HSEPredivValue = RCC_HSE_PREDIV_DIV1;
  RCC_OscInitStruct.HSIState = RCC_HSI_ON;
  RCC_OscInitStruct.PLL.PLLState = RCC_PLL_ON;
  RCC_OscInitStruct.PLL.PLLSource = RCC_PLLSOURCE_HSE;
  RCC_OscInitStruct.PLL.PLLMUL = RCC_PLL_MUL9;
  if (HAL_RCC_OscConfig(&RCC_OscInitStruct) != HAL_OK)
  {
    Error_Handler();
  }

  /** Initializes the CPU, AHB and APB buses clocks
  */
  RCC_ClkInitStruct.ClockType = RCC_CLOCKTYPE_HCLK|RCC_CLOCKTYPE_SYSCLK
                              |RCC_CLOCKTYPE_PCLK1|RCC_CLOCKTYPE_PCLK2;
  RCC_ClkInitStruct.SYSCLKSource = RCC_SYSCLKSOURCE_PLLCLK;
  RCC_ClkInitStruct.AHBCLKDivider = RCC_SYSCLK_DIV1;
  RCC_ClkInitStruct.APB1CLKDivider = RCC_HCLK_DIV2;
  RCC_ClkInitStruct.APB2CLKDivider = RCC_HCLK_DIV1;

  if (HAL_RCC_ClockConfig(&RCC_ClkInitStruct, FLASH_LATENCY_2) != HAL_OK)
  {
    Error_Handler();
  }
}

/**
  * @brief SPI1 Initialization Function
  * @param None
  * @retval None
  */
static void MX_SPI1_Init(void)
{

  /* USER CODE BEGIN SPI1_Init 0 */

  /* USER CODE END SPI1_Init 0 */

  /* USER CODE BEGIN SPI1_Init 1 */

  /* USER CODE END SPI1_Init 1 */
  /* SPI1 parameter configuration*/
  hspi1.Instance = SPI1;
  hspi1.Init.Mode = SPI_MODE_MASTER;
  hspi1.Init.Direction = SPI_DIRECTION_2LINES;
  hspi1.Init.DataSize = SPI_DATASIZE_8BIT;
  hspi1.Init.CLKPolarity = SPI_POLARITY_LOW;
  hspi1.Init.CLKPhase = SPI_PHASE_1EDGE;
  hspi1.Init.NSS = SPI_NSS_SOFT;
  hspi1.Init.BaudRatePrescaler = SPI_BAUDRATEPRESCALER_16;
  hspi1.Init.FirstBit = SPI_FIRSTBIT_MSB;
  hspi1.Init.TIMode = SPI_TIMODE_DISABLE;
  hspi1.Init.CRCCalculation = SPI_CRCCALCULATION_DISABLE;
  hspi1.Init.CRCPolynomial = 10;
  if (HAL_SPI_Init(&hspi1) != HAL_OK)
  {
    Error_Handler();
  }
  /* USER CODE BEGIN SPI1_Init 2 */

  /* USER CODE END SPI1_Init 2 */

}



/**
  * @brief USART1 Initialization Function
  * @param None
  * @retval None
  */
static void MX_USART1_UART_Init(void)
{

  /* USER CODE BEGIN USART1_Init 0 */

  /* USER CODE END USART1_Init 0 */

  /* USER CODE BEGIN USART1_Init 1 */

  /* USER CODE END USART1_Init 1 */
  huart1.Instance = USART1;
  huart1.Init.BaudRate = 115200;
  huart1.Init.WordLength = UART_WORDLENGTH_8B;
  huart1.Init.StopBits = UART_STOPBITS_1;
  huart1.Init.Parity = UART_PARITY_NONE;
  huart1.Init.Mode = UART_MODE_TX_RX;
  huart1.Init.HwFlowCtl = UART_HWCONTROL_NONE;
  huart1.Init.OverSampling = UART_OVERSAMPLING_16;
  if (HAL_UART_Init(&huart1) != HAL_OK)
  {
    Error_Handler();
  }
  /* USER CODE BEGIN USART1_Init 2 */

  /* USER CODE END USART1_Init 2 */

}

/**
  * Enable DMA controller clock
  */
static void MX_DMA_Init(void)
{

  /* DMA controller clock enable */
  __HAL_RCC_DMA1_CLK_ENABLE();

  /* DMA interrupt init */
  /* DMA1_Channel3_IRQn interrupt configuration */
  HAL_NVIC_SetPriority(DMA1_Channel3_IRQn, 0, 0);
  HAL_NVIC_EnableIRQ(DMA1_Channel3_IRQn);

}

/**
  * @brief GPIO Initialization Function
  * @param None
  * @retval None
  */
static void MX_GPIO_Init(void)
{
/* USER CODE BEGIN MX_GPIO_Init_1 */
  GPIO_InitTypeDef GPIO_InitStruct = {0};
/* USER CODE END MX_GPIO_Init_1 */

  /* GPIO Ports Clock Enable */
  __HAL_RCC_GPIOA_CLK_ENABLE();

/* USER CODE BEGIN MX_GPIO_Init_2 */
  /* 使能 GPIOA 时钟已在上方完成 */

  /*------------------ SPI1 引脚配置 (SCK, MOSI, CS) ------------------*/

  /* SPI1 SCK -> PA5 */
  GPIO_InitStruct.Pin = GPIO_PIN_5;
  GPIO_InitStruct.Mode = GPIO_MODE_AF_PP;
  GPIO_InitStruct.Speed = GPIO_SPEED_FREQ_HIGH;
  HAL_GPIO_Init(GPIOA, &GPIO_InitStruct);

  /* SPI1 MISO -> PA6 (此引脚在您的代码中被注释，如果需要读取则应配置为输入) */
  // GPIO_InitStruct.Pin = GPIO_PIN_6;
  // GPIO_InitStruct.Mode = GPIO_MODE_INPUT;
  // GPIO_InitStruct.Pull = GPIO_PULLUP;
  // HAL_GPIO_Init(GPIOA, &GPIO_InitStruct);

  /* SPI1 MOSI -> PA7 */
  GPIO_InitStruct.Pin = GPIO_PIN_7;
  GPIO_InitStruct.Mode = GPIO_MODE_AF_PP;
  GPIO_InitStruct.Speed = GPIO_SPEED_FREQ_HIGH;
  HAL_GPIO_Init(GPIOA, &GPIO_InitStruct);

  /* 手动管理 CS 引脚（片选） -> PA4 */
  GPIO_InitStruct.Pin = GPIO_PIN_4;
  GPIO_InitStruct.Mode = GPIO_MODE_OUTPUT_PP;
  GPIO_InitStruct.Speed = GPIO_SPEED_FREQ_HIGH;
  HAL_GPIO_Init(GPIOA, &GPIO_InitStruct);
  HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_SET); // 默认拉高片 ? ，SPI空闲

  /*------------------ USART1 引脚配置 (TX, RX) [已添加] ------------------*/

  /* USART1 TX -> PA9 */
  GPIO_InitStruct.Pin = GPIO_PIN_9;
  GPIO_InitStruct.Mode = GPIO_MODE_AF_PP; // 复用推挽输出
  GPIO_InitStruct.Speed = GPIO_SPEED_FREQ_HIGH;
  HAL_GPIO_Init(GPIOA, &GPIO_InitStruct);

  /* USART1 RX -> PA10 */
  GPIO_InitStruct.Pin = GPIO_PIN_10;
  GPIO_InitStruct.Mode = GPIO_MODE_INPUT;     // 推荐配置为输入模 ???
  GPIO_InitStruct.Pull = GPIO_PULLUP;       // 配置为上拉输入，可防止 ? 线空闲时出现干 ???
  HAL_GPIO_Init(GPIOA, &GPIO_InitStruct);

/* USER CODE END MX_GPIO_Init_2 */
}

/* USER CODE BEGIN 4 */

/**
  * @brief  通过SPI-DMA向FPGA写入一个命令和32位数据.
  * @param  cmd:  要发送的8位命令 (见FPGA_CMD_* 宏定义).
  * @param  data: 要发送的32位数据.
  * @retval None
  */
void FPGA_Write_DMA(uint8_t cmd, uint32_t data)
{
    static uint8_t spi_tx_buffer[5]; // 1字节命令 + 4字节数据

    // 等待上一次DMA传输完成
    while (g_spi_is_busy) {}

    // 填充发送缓冲区 (MSB first)
    spi_tx_buffer[0] = cmd;
    spi_tx_buffer[1] = (uint8_t)(data >> 24);
    spi_tx_buffer[2] = (uint8_t)(data >> 16);
    spi_tx_buffer[3] = (uint8_t)(data >> 8);
    spi_tx_buffer[4] = (uint8_t)(data);

    // 片选拉低，开始通信
    HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_RESET);

    // 设置SPI为忙碌状态
    g_spi_is_busy = 1;

    // 启动DMA传输
    if (HAL_SPI_Transmit_DMA(&hspi1, spi_tx_buffer, 5) != HAL_OK)
    {
        // 如果启动失败，立即清除标志并拉高片选
        g_spi_is_busy = 0;
        HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_SET);
    }
}

/**
  * @brief  通过SPI-DMA向FPGA发送一个读命令，并接收FPGA返回的32位数据. (NEW)
  * @note   这是一个非阻塞函数，它会立即返回。结果将在中断中处理。
  * @param  cmd:  要发送的8位读命令.
  * @param  pRxBuffer: 指向一个5字节缓冲区的指针，用于存储接收到的原始数据.
  * @retval HAL_StatusTypeDef: HAL库的函数执行状态.
  */
HAL_StatusTypeDef FPGA_Read_DMA(uint8_t cmd, uint8_t* pRxBuffer)
{
    static uint8_t spi_tx_buffer[5];

    // 等待上一次DMA传输完成
    while (g_spi_is_busy) {}

    // 填充发送缓冲区 (我们只关心命令，数据部分是虚拟的)
    spi_tx_buffer[0] = cmd;
    spi_tx_buffer[1] = 0;
    spi_tx_buffer[2] = 0;
    spi_tx_buffer[3] = 0;
    spi_tx_buffer[4] = 0;

    // 片选拉低，开始通信
    HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_RESET);
    g_spi_is_busy = 1;

    // 启动DMA双向传输
    return HAL_SPI_TransmitReceive_DMA(&hspi1, spi_tx_buffer, pRxBuffer, 5);
}

/**
  * @brief  SPI DMA传输完成回调函数.
  * @param  hspi: SPI句柄.
  * @retval None
  */
void HAL_SPI_TxCpltCallback(SPI_HandleTypeDef *hspi)
{
    if (hspi->Instance == SPI1)
    {
        // 片选拉高，结束通信
        HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_SET);
        // 清除SPI忙碌标志
        g_spi_is_busy = 0;
    }
}

/**
  * @brief  SPI DMA双向传输完成回调函数. (NEW)
  * @param  hspi: SPI句柄.
  * @retval None
  */
void HAL_SPI_TxRxCpltCallback(SPI_HandleTypeDef *hspi)
{
    if (hspi->Instance == SPI1)
    {
        // 片选拉高，结束通信
        HAL_GPIO_WritePin(GPIOA, GPIO_PIN_4, GPIO_PIN_SET);
        // 清除SPI忙碌标志
        g_spi_is_busy = 0;
    }
}

/**
  * @brief  根据期望输出电压和频率，计算FPGA的16位幅度参数.
  * @note   此函数基于一个简化的线性模型，实际应用中可能需要根据硬件电路进行校准.
  *         FPGA内部使用16位有符号数表示幅度，32767对应最大输出.
  * @param  target_voltage_v: 期望的输出电压 (单位: V).
  * @param  frequency_hz: 当前频率 (单位: Hz)，用于可能的频率补偿.
  * @retval 16位有符号幅度值.
  */
int16_t Calculate_FPGA_Input_Amplitude_Command(float target_voltage_v, float frequency_hz)
{
    // 假设3.3V系统，DAC最大输出对应3.0V
    const float MAX_VOLTAGE = 10.8f;
    const int16_t MAX_AMP_VALUE = 32767;

    // 频率补偿 (此处为占位符，可以根据实际测试数据填充)
    // 例如: if (frequency_hz > 50000) { compensation = 0.95; }
    float compensation = 1.0f;

    if (target_voltage_v > MAX_VOLTAGE) {
        target_voltage_v = MAX_VOLTAGE;
    } else if (target_voltage_v < 0) {
        target_voltage_v = 0;
    }

    float calculated_amp = (target_voltage_v / (MAX_VOLTAGE * compensation)) * MAX_AMP_VALUE;

    return (int16_t)calculated_amp;
}




/**
  * @brief  UART接收完成回调函数.
  * @note   在此函数中解析来自串口屏的9字节数据帧.
  *         协议: 9字节帧 (e.g., 5A A5 06 83 00 01 01 00 0D)
  *         - 0,1: 0x5A, 0xA5 (帧头)
  *         - 2:   数据长度 (e.g., 0x06)
  *         - 3:   指令 (e.g., 0x83 for Write)
  *         - 4,5: 变量地址 (16-bit, Big Endian)
  *         - 6,7: 数据 (16-bit, Big Endian)
  *         - 8:   校验和或帧尾
  * @param  huart: UART句柄.
  * @retval None
  */
void HAL_UART_RxCpltCallback(UART_HandleTypeDef *huart)
{
    if (huart->Instance == USART1)
    {
        // 1. 校验帧头和写指令
        if (g_uart_rx_buffer[0] == 0x5A && g_uart_rx_buffer[1] == 0xA5 && g_uart_rx_buffer[3] == 0x83)
        {
            // 2. 提取16位地址和16位数据 (高位在前)
            uint16_t address = ((uint16_t)g_uart_rx_buffer[4] << 8) | g_uart_rx_buffer[5];
            // CORRECTED: Data is in the last two bytes of the 9-byte frame.
            uint16_t data_raw = ((uint16_t)g_uart_rx_buffer[7] << 8) | g_uart_rx_buffer[8];

            // 3. 根据地址和当前模式更新对应的全局变量 (状态感知)
            switch (address)
            {
                case 0x0000: // 状态变量 (0: 第二问, 1: 第三四问)
                    g_Current_Mode = (uint8_t)data_raw;
                    break;

                case 0x0001: // 第二问频率 (单位: 百赫兹)
                    if (g_Current_Mode == 0) { // 只在模式0下接受此参数
                        g_Freq_2_Recieve = data_raw;
                    }
                    break;

                case 0x0002: // 第三四问频率 (单位: Hz)
                    if (g_Current_Mode == 1) { // 只在模式1下接受此参数
                        g_Freq_3_4_Recieve = data_raw;
                    }
                    break;

                case 0x0003: // 第三四问幅度 (0-30, 代表0-3.0V)
                    if (g_Current_Mode == 1) { // 只在模式1下接受此参数
                        g_Amplitude_3_4_Recieve_V = (float)data_raw / 10.0f;
                    }
                    break;
                
                case 0x0004: // (NEW) 触发I/Q读取的指令地址
                    g_trigger_read_iq = 1;
                    break;

                default:
                    // 未知地址，忽略
                    break;
            }
        }

        // 4. 重新启动UART中断接收，准备接收下一帧
        HAL_UART_Receive_IT(&huart1, g_uart_rx_buffer, UART_RX_BUFFER_SIZE);
    }
}

/**
  * @brief  Calculates the required DAC input voltage to achieve a desired output voltage
  *         after passing through an external low-pass filter.
  * @param  desired_output_voltage: The target voltage after the filter (V).
  * @param  frequency_hz: The frequency of the sine wave (Hz).
  * @retval The compensated voltage that the DAC should generate (V).
  */
float Calculate_Compensated_Input_Voltage(float desired_output_voltage, float frequency_hz)
{
    // Define PI if not already defined by math.h
    #ifndef M_PI
    #define M_PI 3.14159265358979323846f
    #endif

    const float numerator = 5.0f;

    // Avoid division by zero or very low frequencies
    if (frequency_hz < 1.0f) {
        // At DC (or near DC), gain is approximately 5.
        return desired_output_voltage / numerator;
    }

    float omega = 2.0f * M_PI * frequency_hz;
    float omega_sq = omega * omega;

    // Denominator of the gain function: sqrt( (1 - 1e-8*ω^2)^2 + (3e-4*ω)^2 )
    float term1 = 1.0f - (1e-8f * omega_sq);
    float term2 = 3e-4f * omega;
    float denominator_of_gain = sqrtf((term1 * term1) + (term2 * term2));

    // Filter gain at the given frequency
    float gain = numerator / denominator_of_gain;

    // To prevent issues, if gain is very small, avoid division by zero.
    if (gain < 1e-9f) {
        // Cannot compensate for a near-zero gain, return a very large number
        // which will be capped later by Calculate_FPGA_Input_Amplitude_Command.
        return 100.0f;
    }

    // Required input voltage is desired output divided by the filter's gain
    float required_input = desired_output_voltage / gain;

    return required_input;
}
/* USER CODE END 4 */
/* USER CODE END 4 */

/**
  * @brief  This function is executed in case of error occurrence.
  * @retval None
  */
void Error_Handler(void)
{
  /* USER CODE BEGIN Error_Handler_Debug */
  char* msg = "ERROR.\r\n";
  HAL_UART_Transmit(&huart1, (uint8_t*)msg, strlen(msg), HAL_MAX_DELAY);
  __disable_irq();
  while (1)
  {
  }
  /* USER CODE END Error_Handler_Debug */
}

#ifdef  USE_FULL_ASSERT
/**
  * @brief  Reports the name of the source file and the source line number
  *         where the assert_param error has occurred.
  * @param  file: pointer to the source file name
  * @param  line: assert_param error line source number
  * @retval None
  */
void assert_failed(uint8_t *file, uint32_t line)
{
  /* USER CODE BEGIN 6 */
  /* User can add his own implementation to report the file name and line number,
     ex: printf("Wrong parameters value: file %s on line %d\r\n", file, line) */
  /* USER CODE END 6 */
}
#endif /* USE_FULL_ASSERT */
