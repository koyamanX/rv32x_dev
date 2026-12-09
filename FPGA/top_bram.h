
declare top_bram interface
{
    input m_clock;
    input p_reset;
    output SCLK;
    input MISO;
    output MOSI;
    output CS;
    input RXD;
    output TXD;
    output LEDR[10];
    output HEX0[7];
    output HEX1[7];
    output HEX2[7];
    output HEX3[7];
    output HEX4[7];
    output HEX5[7];
    input SW[10];
    input mmc_clk;
}