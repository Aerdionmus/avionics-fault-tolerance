library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_record_fault_adapter is
    port (
        clk                 : in  std_logic;
        rst_n               : in  std_logic;
        request_accept      : in  std_logic;
        raw_valid           : in  std_logic;
        raw_sequence_id     : in  std_logic_vector(15 downto 0);
        raw_data            : in  std_logic_vector(15 downto 0);
        fault_enable        : in  std_logic;
        -- 00 normal, 01 data corruption, 10 valid suppression, 11 stale sequence.
        fault_type          : in  std_logic_vector(1 downto 0);
        data_xor_mask       : in  std_logic_vector(15 downto 0);
        sequence_xor_mask   : in  std_logic_vector(15 downto 0);
        delay_cycles        : in  natural range 0 to 255;
        adapted_valid       : out std_logic;
        adapted_sequence_id : out std_logic_vector(15 downto 0);
        adapted_data        : out std_logic_vector(15 downto 0)
    );
end entity tb_record_fault_adapter;

architecture rtl of tb_record_fault_adapter is
    signal fault_enable_reg      : std_logic := '0';
    signal fault_type_reg        : std_logic_vector(1 downto 0) := "00";
    signal data_xor_mask_reg     : std_logic_vector(15 downto 0) := (others => '0');
    signal sequence_xor_mask_reg : std_logic_vector(15 downto 0) := (others => '0');
    signal delay_remaining       : natural range 0 to 255 := 0;
begin
    profile_and_delay : process (clk)
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                fault_enable_reg      <= '0';
                fault_type_reg        <= "00";
                data_xor_mask_reg     <= (others => '0');
                sequence_xor_mask_reg <= (others => '0');
                delay_remaining       <= 0;
            elsif request_accept = '1' then
                assert fault_enable /= '1' or fault_type /= "01" or
                       data_xor_mask /= x"0000"
                    report "DATA_CORRUPTION requires a nonzero data_xor_mask"
                    severity failure;
                assert fault_enable /= '1' or fault_type /= "11" or
                       sequence_xor_mask /= x"0000"
                    report "STALE_SEQUENCE requires a nonzero sequence_xor_mask"
                    severity failure;

                fault_enable_reg      <= fault_enable;
                fault_type_reg        <= fault_type;
                data_xor_mask_reg     <= data_xor_mask;
                sequence_xor_mask_reg <= sequence_xor_mask;
                delay_remaining       <= delay_cycles;
            elsif delay_remaining > 0 then
                delay_remaining <= delay_remaining - 1;
            end if;
        end if;
    end process profile_and_delay;

    record_adaptation : process (
        raw_valid,
        raw_sequence_id,
        raw_data,
        fault_enable_reg,
        fault_type_reg,
        data_xor_mask_reg,
        sequence_xor_mask_reg,
        delay_remaining
    )
    begin
        adapted_valid       <= '0';
        adapted_sequence_id <= raw_sequence_id;
        adapted_data        <= raw_data;

        if delay_remaining = 0 then
            adapted_valid <= raw_valid;
        end if;

        if fault_enable_reg = '1' then
            case fault_type_reg is
                when "00" =>
                    null;
                when "01" =>
                    adapted_data <= std_logic_vector(
                        unsigned(raw_data) xor unsigned(data_xor_mask_reg)
                    );
                when "10" =>
                    adapted_valid <= '0';
                when "11" =>
                    adapted_sequence_id <= std_logic_vector(
                        unsigned(raw_sequence_id) xor
                        unsigned(sequence_xor_mask_reg)
                    );
                when others =>
                    adapted_valid <= '0';
            end case;
        end if;
    end process record_adaptation;
end architecture rtl;
