# Elec-Design-Contest-Circuit-Model-Explorer

这是一个基于 **STM32F103** 和 **FPGA** 的协同设计系统，主要用于**信号产生（DDS）**和**自适应滤波（LMS）**实验。项目包含 STM32 控制代码和 FPGA 硬件描述代码。

## 📁 目录结构

*   **FPGA/**: 包含 FPGA 的 Verilog/SystemVerilog 源码、约束文件 (.xdc) 和内存初始化文件 (.mem)。
*   **STM32/**: 包含 STM32F103 的控制程序源码 (main.c)。

## 🚀 功能说明

本系统通过 STM32 与 FPGA 的 SPI 通信，实现了以下功能模式：

1.  **模式 0 (固定频率最大幅度)**: FPGA 输出固定频率、最大幅度的正弦波。
2.  **模式 1 (可调参数)**: 用户可以通过串口屏 (HMI) 设置频率和幅度，STM32 将参数发送给 FPGA，FPGA 实时调整输出。
3.  **模式 2 (学习模式)**: 启动 LMS 自适应滤波器学习过程。STM32 发送指令触发 FPGA 内部的训练逻辑。

## 🛠️ 硬件需求

*   **MCU**: STM32F103 系列 (如 STM32F103RCT6)
*   **FPGA**: Xilinx Artix-7 / Spartan-7 (或其他支持 Vivado 的型号)
*   **外设**:
    *   高速 DAC (用于波形输出)
    *   高速 ADC (用于信号采集)
    *   串口屏 (HMI, 用于参数设置)

## 🧩 FPGA IP 核使用

本项目在 Vivado 环境下开发，使用了以下 Xilinx IP 核：

1.  **Clock Wizard (PLL)**: 将 50MHz 输入时钟倍频/分频至 25MHz 系统时钟。
2.  **Block Memory Generator (ROM)**:
    *   `rom_noise`: 存储噪声数据，用于 LMS 滤波实验。
    *   (DDS 查找表通过 `sine_bipolar.mem` 文件实现，未使用 IP 核)。
3.  **ILA (Integrated Logic Analyzer)**: 用于在线调试，观察内部信号波形。

## 💡 核心算法

### 1. 直接数字频率合成 (DDS)
*   **文件**: `sine_wave_generator.v`
*   **原理**: 使用相位累加器和正弦查找表 (LUT) 生成波形。
*   **特点**:
    *   **单一时钟域设计**: 所有逻辑运行在 50MHz 时钟下，消除了跨时钟域 (CDC) 问题。
    *   **幅度控制**: 通过乘法器实时调整输出幅度。

### 2. LMS 自适应滤波器
*   **文件**: `adaptive_filter_lms.sv`
*   **原理**: 最小均方误差 (Least Mean Squares) 算法。
*   **流程**:
    *   滤波器输出 $y(n) = \mathbf{w}^T(n) \mathbf{x}(n)$
    *   误差计算 $e(n) = d(n) - y(n)$
    *   权重更新 $\mathbf{w}(n+1) = \mathbf{w}(n) + \mu e(n) \mathbf{x}(n)$
*   **应用**: 用于从噪声中恢复原始信号或进行系统辨识。

## 📖 使用说明

### STM32 端
1.  使用 Keil 或 STM32CubeIDE 打开项目。
2.  确保 `main.c` 中的引脚配置与您的硬件连接一致（特别是 SPI 和 UART 引脚）。
3.  编译并下载程序到 STM32F103。

### FPGA 端
1.  使用 Vivado 创建新工程。
2.  添加 `FPGA/` 目录下的所有源文件 (.v, .sv, .mem) 和约束文件 (.xdc)。
3.  根据您的开发板型号，重新配置 IP 核（主要是 PLL）。
4.  综合、实现并生成 Bitstream。
5.  下载 Bitstream 到 FPGA。

### 运行
1.  连接 STM32 与 FPGA 的 SPI 接口 (SCK, MOSI, CS)。
2.  连接串口屏到 STM32 的 UART 接口。
3.  上电复位，通过串口屏切换模式并观察 DAC 输出波形。
