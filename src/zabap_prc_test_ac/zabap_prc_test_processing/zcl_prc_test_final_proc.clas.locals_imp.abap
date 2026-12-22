CLASS lcl_transition DEFINITION INHERITING FROM zcl_prc_transition_handlr_base FINAL.
  PROTECTED SECTION.
    METHODS perform_transition  REDEFINITION.
    METHODS get_success_message REDEFINITION.
ENDCLASS.


CLASS lcl_transition IMPLEMENTATION.

  METHOD perform_transition.
    r_new_state = zif_prc_process=>co_finished.

    " The business change; not saved with an error, except for findings (START -> START)
    MODIFY zprc_test_bgpf FROM @( VALUE #( id = zcl_prc_test_final_proc=>co_marker_id ) ).

    DATA(final)   = xsdbool( i_processed_object_ext_id CP |{ zcl_prc_test_final_proc=>co_prefix-final }*| ).
    DATA(error)   = xsdbool( i_processed_object_ext_id CP |{ zcl_prc_test_final_proc=>co_prefix-error }*| ).
    DATA(finding) = xsdbool( i_processed_object_ext_id CP |{ zcl_prc_test_final_proc=>co_prefix-finding }*| ).

    IF final = abap_true OR error = abap_true OR finding = abap_true.
      " Forced error in &1
      MESSAGE e004(zprc_test_proc) WITH zcl_prc_test_final_proc=>co_process_name INTO DATA(text) ##NEEDED.
      get_message_handler( )->add_message_from_sy( i_fail_step = error ).
    ENDIF.

    IF finding = abap_true.
      r_new_state = zif_prc_process=>co_start.
    ENDIF.
  ENDMETHOD.


  METHOD get_success_message.
    " Transition from &1 successful
    MESSAGE s002(zprc_test_proc) WITH zif_prc_process=>co_start INTO DATA(success) ##NEEDED.
    r_message = sy_message( ).
  ENDMETHOD.

ENDCLASS.
