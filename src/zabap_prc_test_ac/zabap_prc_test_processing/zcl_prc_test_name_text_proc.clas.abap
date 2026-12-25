"! <p class="shorttext synchronized">PRC Test: Process with texts</p>
"! Texts of the process and its states, also missing, too long and with an exception.
"! CALLS counts how often a text was requested.
CLASS zcl_prc_test_name_text_proc DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_prc_process.

    CONSTANTS co_class_name   TYPE zprc_process_impl_class VALUE 'ZCL_PRC_TEST_NAME_TEXT_PROC'.
    CONSTANTS co_process_name TYPE zprc_process_name       VALUE 'TEST_NAME_TEXT'.
    CONSTANTS co_process_text TYPE string                  VALUE `Process with texts` ##NO_TEXT.
    CONSTANTS co_state_text   TYPE string                  VALUE `State with a text` ##NO_TEXT.

    CONSTANTS: BEGIN OF co_state,
                 with_text TYPE zif_prc_process=>ty_state VALUE 'WITH_TEXT',
                 long_text TYPE zif_prc_process=>ty_state VALUE 'LONG_TEXT',
                 exception TYPE zif_prc_process=>ty_state VALUE 'EXCEPTION',
                 unknown   TYPE zif_prc_process=>ty_state VALUE 'UNKNOWN',
               END OF co_state.

    CLASS-DATA calls TYPE i.
ENDCLASS.



CLASS zcl_prc_test_name_text_proc IMPLEMENTATION.

  METHOD zif_prc_process~get_process_name.
    r_process_name = co_process_name.
  ENDMETHOD.

  METHOD zif_prc_process~get_process_name_text.
    calls += 1.
    r_text = co_process_text.
  ENDMETHOD.

  METHOD zif_prc_process~get_state_text.
    calls += 1.
    CASE i_state.
      WHEN co_state-with_text.
        r_text = co_state_text.
      WHEN co_state-long_text.
        r_text = repeat( val = `x`
                         occ = 100 ).
      WHEN co_state-exception.
        " Unchecked exception of a consumer
        DATA(zero) = 0.
        r_text = |{ 1 / zero }|.
    ENDCASE.
  ENDMETHOD.

  METHOD zif_prc_process~get_transitions.
    r_transitions = VALUE #( ( start_state = zif_prc_process~co_start end_state = zif_prc_process~co_finished ) ).
  ENDMETHOD.

  METHOD zif_prc_process~get_transition_handler.
    " Never processed
    CLEAR r_transition_handler.
  ENDMETHOD.

  METHOD zif_prc_process~get_url_for_processed_object.
    CLEAR r_relative_url.
  ENDMETHOD.
ENDCLASS.
