library ieee;
use ieee.std_logic_1164.all;

entity transaction_controller is
    generic (
        LANE_RESPONSE_TIMEOUT_CYCLES : positive := 2
    );
    port (
        clk                : in  std_logic;
        rst_n              : in  std_logic;

        sample_valid       : in  std_logic;
        sample_data        : in  std_logic_vector(15 downto 0);
        sample_sequence_id : in  std_logic_vector(15 downto 0);

        response_valid     : in  std_logic;
        response_ready     : in  std_logic;

        sample_ready          : out std_logic;
        captured_sample_data  : out std_logic_vector(15 downto 0);
        captured_sequence_id  : out std_logic_vector(15 downto 0);
        transaction_pending   : out std_logic;
        collection_active     : out std_logic;
        transaction_close     : out std_logic
    );
end entity transaction_controller;

architecture rtl of transaction_controller is
    type state_t is (IDLE, COLLECT, WAIT_RESPONSE);

    signal state_reg : state_t;
    signal elapsed_cycles : natural range 0 to LANE_RESPONSE_TIMEOUT_CYCLES - 1;
    signal captured_sample_data_reg : std_logic_vector(15 downto 0);
    signal captured_sequence_id_reg : std_logic_vector(15 downto 0);
begin
    captured_sample_data <= captured_sample_data_reg;
    captured_sequence_id <= captured_sequence_id_reg;

    state_update : process (clk)
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                state_reg                 <= IDLE;
                captured_sample_data_reg <= (others => '0');
                captured_sequence_id_reg <= (others => '0');
                elapsed_cycles            <= 0;
            else
                case state_reg is
                    when IDLE =>
                        if sample_valid = '1' then
                            captured_sample_data_reg <= sample_data;
                            captured_sequence_id_reg <= sample_sequence_id;
                            elapsed_cycles            <= 0;
                            state_reg                 <= COLLECT;
                        end if;

                    when COLLECT =>
                        if elapsed_cycles < LANE_RESPONSE_TIMEOUT_CYCLES - 1 then
                            elapsed_cycles <= elapsed_cycles + 1;
                        else
                            elapsed_cycles <= 0;
                            state_reg      <= WAIT_RESPONSE;
                        end if;

                    when WAIT_RESPONSE =>
                        if response_valid = '1' and response_ready = '1' then
                            state_reg      <= IDLE;
                            elapsed_cycles <= 0;
                        end if;
                end case;
            end if;
        end if;
    end process state_update;

    state_outputs : process (rst_n, state_reg, elapsed_cycles)
    begin
        sample_ready       <= '0';
        collection_active  <= '0';
        transaction_pending <= '0';
        transaction_close  <= '0';

        if state_reg = COLLECT or state_reg = WAIT_RESPONSE then
            transaction_pending <= '1';
        end if;

        if rst_n = '1' then
            if state_reg = IDLE then
                sample_ready <= '1';
            elsif state_reg = COLLECT then
                collection_active <= '1';
                if elapsed_cycles = LANE_RESPONSE_TIMEOUT_CYCLES - 1 then
                    transaction_close <= '1';
                end if;
            end if;
        end if;
    end process state_outputs;
end architecture rtl;
