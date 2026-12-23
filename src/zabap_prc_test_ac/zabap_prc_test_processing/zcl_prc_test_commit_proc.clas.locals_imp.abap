"! Executes the actions of the payload one after the other
CLASS lcl_transition DEFINITION INHERITING FROM zcl_prc_transition_handlr_base FINAL.
  PROTECTED SECTION.
    METHODS perform_transition  REDEFINITION.
    METHODS get_success_message REDEFINITION.

  PRIVATE SECTION.
    METHODS execute IMPORTING i_action TYPE zcl_prc_test_commit_proc=>ty_action
                    RAISING   zcx_prc_unit_of_work_failed.

    METHODS change_rap_buffer RAISING zcx_prc_unit_of_work_failed.
ENDCLASS.


CLASS lcl_transition IMPLEMENTATION.

  METHOD perform_transition.
    r_new_state = zif_prc_process=>co_finished.

    LOOP AT zcl_prc_test_commit_proc=>actions( c_payload_json ) INTO DATA(action).
      execute( action ).
      IF action = zcl_prc_test_commit_proc=>co_action-finding.
        r_new_state = zif_prc_process=>co_start.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.


  METHOD execute.
    CASE i_action.
      WHEN zcl_prc_test_commit_proc=>co_action-change.
        MODIFY zprc_test_bgpf FROM @( VALUE #( id = zcl_prc_test_commit_proc=>co_marker_id ) ).
      WHEN zcl_prc_test_commit_proc=>co_action-rap_change.
        change_rap_buffer( ).
      WHEN zcl_prc_test_commit_proc=>co_action-commit_work.
        COMMIT WORK.
      WHEN zcl_prc_test_commit_proc=>co_action-commit_and_wait.
        COMMIT WORK AND WAIT.
      WHEN zcl_prc_test_commit_proc=>co_action-commit_bapi.
        zcl_prc_test_commit_wrap=>bapi_transaction_commit( ).
      WHEN zcl_prc_test_commit_proc=>co_action-commit_entities.
        COMMIT ENTITIES.
      WHEN zcl_prc_test_commit_proc=>co_action-commit_simulation.
        COMMIT ENTITIES IN SIMULATION MODE.
      WHEN zcl_prc_test_commit_proc=>co_action-database_commit.
        zcl_prc_test_commit_wrap=>database_commit( ).
      WHEN zcl_prc_test_commit_proc=>co_action-wait.
        WAIT UP TO 1 SECONDS.
      WHEN zcl_prc_test_commit_proc=>co_action-remote_call.
        zcl_prc_test_commit_wrap=>remote_call( ).
      WHEN zcl_prc_test_commit_proc=>co_action-rollback.
        ROLLBACK ENTITIES.
      WHEN zcl_prc_test_commit_proc=>co_action-finding.
        " Forced error in &1
        MESSAGE e004(zprc_test_proc) WITH i_action INTO DATA(finding) ##NEEDED.
        get_message_handler( )->add_message_from_sy( i_fail_step = abap_false ).
      WHEN zcl_prc_test_commit_proc=>co_action-error.
        " Forced error in &1
        MESSAGE e004(zprc_test_proc) WITH i_action INTO DATA(error) ##NEEDED.
        get_message_handler( )->add_message_from_sy( ).
      WHEN zcl_prc_test_commit_proc=>co_action-exception.
        RAISE EXCEPTION NEW cx_sy_zerodivide( ).
      WHEN OTHERS.
        " A wrong action is a mistake in the test
        ASSERT 1 = 2.
    ENDCASE.
  ENDMETHOD.


  METHOD change_rap_buffer.
    MODIFY ENTITIES OF zr_prc_test_raperr
           ENTITY RapErr
           CREATE FIELDS ( Text ) WITH VALUE #( ( %cid = 'TEST' Text = zcl_prc_test_commit_proc=>co_rap_text ) )
           FAILED DATA(failed)
           REPORTED DATA(reported).
    get_message_handler( )->add_eml_modify_result( i_failed   = failed
                                                   i_reported = reported ).
  ENDMETHOD.


  METHOD get_success_message.
    " Transition from &1 successful
    MESSAGE s002(zprc_test_proc) WITH zif_prc_process=>co_start INTO DATA(success) ##NEEDED.
    r_message = sy_message( ).
  ENDMETHOD.

ENDCLASS.
