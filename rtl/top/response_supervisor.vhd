library ieee;
use ieee.std_logic_1164.all;
use work.avft_types_pkg.all;

entity response_supervisor is
    port (
        clk                         : in  std_logic;
        rst_n                       : in  std_logic;
        transaction_close          : in  std_logic;
        transaction_sequence_id    : in  std_logic_vector(15 downto 0);
        selected_result_valid      : in  std_logic;
        selected_result_sequence_id : in  std_logic_vector(15 downto 0);
        selected_result_data       : in  std_logic_vector(15 downto 0);
        current_system_mode        : in  system_mode_t;
        isolation_request          : in  std_logic;
        promotion_request          : in  std_logic;
        outlier_id_valid           : in  std_logic;
        outlier_id                 : in  std_logic_vector(1 downto 0);
        response_ready             : in  std_logic;

        response_valid       : out std_logic;
        response_sequence_id : out std_logic_vector(15 downto 0);
        result_valid         : out std_logic;
        result_data          : out std_logic_vector(15 downto 0);
        result_quality       : out result_quality_t;
        diagnostic_event     : out std_logic;
        outlier_id_valid_out : out std_logic;
        outlier_id_out       : out std_logic_vector(1 downto 0)
    );
end entity response_supervisor;

architecture rtl of response_supervisor is
    type state_t is (EMPTY, RESPONSE_HELD);

    signal state_reg               : state_t;
    signal response_valid_reg      : std_logic;
    signal response_sequence_reg   : std_logic_vector(15 downto 0);
    signal result_valid_reg        : std_logic;
    signal result_data_reg         : std_logic_vector(15 downto 0);
    signal result_quality_reg      : result_quality_t;
    signal diagnostic_event_reg    : std_logic;
    signal outlier_valid_reg       : std_logic;
    signal outlier_id_reg          : std_logic_vector(1 downto 0);
begin
    response_valid       <= response_valid_reg;
    response_sequence_id <= response_sequence_reg;
    result_valid         <= result_valid_reg;
    result_data          <= result_data_reg;
    result_quality       <= result_quality_reg;
    diagnostic_event     <= diagnostic_event_reg;
    outlier_id_valid_out <= outlier_valid_reg;
    outlier_id_out       <= outlier_id_reg;

    response_state : process (clk)
        variable selected_is_valid : boolean;
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                state_reg             <= EMPTY;
                response_valid_reg    <= '0';
                response_sequence_reg <= (others => '0');
                result_valid_reg      <= '0';
                result_data_reg       <= (others => '0');
                result_quality_reg    <= RESULT_QUALITY_NOMINAL;
                diagnostic_event_reg  <= '0';
                outlier_valid_reg     <= '0';
                outlier_id_reg        <= "00";
            else
                case state_reg is
                    when EMPTY =>
                        if transaction_close = '1' then
                            selected_is_valid :=
                                selected_result_valid = '1' and
                                selected_result_sequence_id =
                                    transaction_sequence_id;

                            state_reg             <= RESPONSE_HELD;
                            response_valid_reg    <= '1';
                            response_sequence_reg <= transaction_sequence_id;

                            if selected_is_valid then
                                result_valid_reg <= '1';
                                result_data_reg  <= selected_result_data;

                                if current_system_mode = MODE_DEGRADED_DUPLEX or
                                   current_system_mode = MODE_SPARE_QUALIFYING or
                                   isolation_request = '1' or
                                   promotion_request = '1' then
                                    result_quality_reg <= RESULT_QUALITY_DEGRADED;
                                else
                                    result_quality_reg <= RESULT_QUALITY_NOMINAL;
                                end if;
                            else
                                result_valid_reg   <= '0';
                                result_data_reg    <= (others => '0');
                                result_quality_reg <= RESULT_QUALITY_INVALID;
                            end if;

                            if not selected_is_valid or
                               outlier_id_valid = '1' or
                               isolation_request = '1' or
                               promotion_request = '1' then
                                diagnostic_event_reg <= '1';
                            else
                                diagnostic_event_reg <= '0';
                            end if;

                            if outlier_id_valid = '1' then
                                outlier_valid_reg <= '1';
                                outlier_id_reg    <= outlier_id;
                            else
                                outlier_valid_reg <= '0';
                                outlier_id_reg    <= "00";
                            end if;
                        end if;

                    when RESPONSE_HELD =>
                        if response_ready = '1' then
                            state_reg          <= EMPTY;
                            response_valid_reg <= '0';
                        end if;
                end case;
            end if;
        end if;
    end process response_state;
end architecture rtl;
