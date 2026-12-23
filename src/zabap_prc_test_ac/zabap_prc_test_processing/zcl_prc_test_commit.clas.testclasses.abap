"! Watch double: counts the calls and reports what it is told
CLASS ltd_commit_watch DEFINITION FINAL FOR TESTING.
  PUBLIC SECTION.
    INTERFACES zif_prc_commit_watch.

    DATA committed TYPE abap_bool.
    DATA calls     TYPE string.
ENDCLASS.


CLASS ltd_commit_watch IMPLEMENTATION.

  METHOD zif_prc_commit_watch~start.
    calls = |{ calls }start |.
  ENDMETHOD.


  METHOD zif_prc_commit_watch~stop.
    calls = |{ calls }stop |.
    r_committed = committed.
  ENDMETHOD.

ENDCLASS.


"! Core layer: when it watches and what the warning looks like
CLASS ltc_core DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION SHORT.

  PRIVATE SECTION.
    TYPES: BEGIN OF ty_result,
             state    TYPE zif_prc_process=>ty_state,
             messages TYPE zif_prc_message_handler=>tt_messages,
             failed   TYPE abap_bool,
           END OF ty_result.

    DATA action LIKE zcl_prc_test_commit_proc=>co_action.
    DATA watch  TYPE REF TO ltd_commit_watch.

    METHODS setup.
    METHODS teardown.

    METHODS warning_added            FOR TESTING.
    METHODS nothing_without_commit   FOR TESTING.
    METHODS business_error           FOR TESTING.
    METHODS unexpected_error         FOR TESTING.
    METHODS without_helper           FOR TESTING.
    METHODS with_helper              FOR TESTING.

    METHODS execute IMPORTING i_actions       TYPE zcl_prc_test_commit_proc=>tt_actions OPTIONAL
                              i_watch         TYPE REF TO zif_prc_commit_watch OPTIONAL
                    RETURNING VALUE(r_result) TYPE ty_result.
    METHODS assert_warning IMPORTING i_message TYPE zif_prc_message_handler=>ty_message_details.
ENDCLASS.


CLASS ltc_core IMPLEMENTATION.

  METHOD setup.
    action = zcl_prc_test_commit_proc=>co_action.
    watch  = NEW #( ).
  ENDMETHOD.


  METHOD teardown.
    ROLLBACK ENTITIES.
  ENDMETHOD.


  METHOD execute.
    DATA(handler) = zcl_prc_msg_handler_for_test=>create( ).
    DATA(core) = CAST zif_prc_processing_step( NEW zcl_prc_step_1_core( i_watch ) ).
    TRY.
        r_result-state = core->execute(
            i_state           = VALUE #( ProcessName               = zcl_prc_test_commit_proc=>co_process_name
                                         FactoryClassName          = zcl_prc_test_commit_proc=>co_class_name
                                         ExternalProcessedObjectID = 'CORE'
                                         State                     = zif_prc_process=>co_start
                                         PayloadJson               = zcl_prc_test_commit_proc=>payload( i_actions ) )
            i_message_handler = handler )-State.
      CATCH zcx_prc_unit_of_work_failed cx_abap_lock_failure cx_sy_no_handler.
        r_result-failed = abap_true.
    ENDTRY.
    r_result-messages = handler->get_messages( ).
  ENDMETHOD.


  METHOD assert_warning.
    cl_abap_unit_assert=>assert_equals( act = i_message-msgid exp = 'ZPRC_PROCESS_MESSAGE' ).
    cl_abap_unit_assert=>assert_equals( act = i_message-msgno exp = '036' ).
    cl_abap_unit_assert=>assert_equals( act = i_message-msgty exp = 'W' ).
  ENDMETHOD.


  METHOD warning_added.
    watch->committed = abap_true.
    DATA(result) = execute( i_watch = watch ).

    cl_abap_unit_assert=>assert_equals( act = watch->calls exp = `start stop ` ).
    cl_abap_unit_assert=>assert_equals( act = lines( result-messages ) exp = 1 ).
    assert_warning( result-messages[ 1 ] ).
    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_finished ).
  ENDMETHOD.


  METHOD nothing_without_commit.
    DATA(result) = execute( i_watch = watch ).

    cl_abap_unit_assert=>assert_equals( act = watch->calls exp = `start stop ` ).
    cl_abap_unit_assert=>assert_initial( result-messages ).
    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_finished ).
  ENDMETHOD.


  METHOD business_error.
    watch->committed = abap_true.
    DATA(result) = execute( i_actions = VALUE #( ( action-error ) )
                            i_watch   = watch ).

    cl_abap_unit_assert=>assert_equals( act = watch->calls exp = `start stop ` ).
    cl_abap_unit_assert=>assert_true( act = result-failed msg = 'The step still fails' ).
    cl_abap_unit_assert=>assert_equals( act = lines( result-messages ) exp = 2 ).
    cl_abap_unit_assert=>assert_equals( act = result-messages[ 1 ]-msgty exp = 'E' ).
    assert_warning( result-messages[ 2 ] ).
  ENDMETHOD.


  METHOD unexpected_error.
    watch->committed = abap_true.
    DATA(result) = execute( i_actions = VALUE #( ( action-exception ) )
                            i_watch   = watch ).

    cl_abap_unit_assert=>assert_equals( act = watch->calls exp = `start stop ` ).
    cl_abap_unit_assert=>assert_true( act = result-failed msg = 'The exception still goes on' ).
    cl_abap_unit_assert=>assert_equals( act = lines( result-messages ) exp = 1 ).
    assert_warning( result-messages[ 1 ] ).
  ENDMETHOD.


  METHOD without_helper.
    " ABAP Cloud, BTP: the Standard ABAP implementation does not exist
    DATA(result) = execute( i_actions = VALUE #( ( action-commit_work ) ) ).

    cl_abap_unit_assert=>assert_initial( result-messages ).
    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_finished ).
  ENDMETHOD.


  METHOD with_helper.
    " The same step with the implementation of the engine
    DATA(result) = execute( i_actions = VALUE #( ( action-commit_work ) )
                            i_watch   = zcl_prc_step_factory=>create_commit_watch( ) ).

    cl_abap_unit_assert=>assert_equals( act = lines( result-messages ) exp = 1 ).
    assert_warning( result-messages[ 1 ] ).
    cl_abap_unit_assert=>assert_equals( act = result-state exp = zif_prc_process=>co_finished ).
  ENDMETHOD.

ENDCLASS.


"! Complete steps in the engine: the warning changes neither state, retry nor header
CLASS ltc_engine DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION MEDIUM.

  PRIVATE SECTION.
    CONSTANTS object_id TYPE zprc_proc_object-ext_processed_object_id VALUE 'COMMIT'.

    TYPES: BEGIN OF ty_result,
             state          TYPE zprc_proc_object-state,
             retry_count    TYPE zprc_proc_object-retry_count,
             retry_datetime TYPE zprc_proc_object-retry_datetime,
             header         TYPE zprc_proc_msg,
             "! Messages ZPRC_PROCESS_MESSAGE/036 of type W in the step
             warnings       TYPE i,
             marker_saved   TYPE abap_bool,
           END OF ty_result.

    DATA action   LIKE zcl_prc_test_commit_proc=>co_action.
    DATA run_uuid TYPE sysuuid_x16.

    METHODS setup.
    METHODS teardown.

    METHODS no_commit                FOR TESTING.
    METHODS commit_work              FOR TESTING.
    METHODS commit_and_wait          FOR TESTING.
    METHODS commit_bapi              FOR TESTING.
    METHODS commit_entities          FOR TESTING.
    METHODS two_commits              FOR TESTING.
    METHODS commit_then_rollback     FOR TESTING.
    METHODS commit_then_finding      FOR TESTING.
    METHODS commit_then_error        FOR TESTING.
    METHODS commit_then_exception    FOR TESTING.
    METHODS commit_simulation        FOR TESTING.
    METHODS empty_rap_buffer         FOR TESTING.
    METHODS database_commit          FOR TESTING.
    METHODS wait                     FOR TESTING.
    METHODS remote_call              FOR TESTING.
    METHODS change_before_stays      FOR TESTING.
    METHODS change_after_rolled_back FOR TESTING.
    METHODS simulation_run           FOR TESTING.

    "! Creates and processes one object, reads the outcome of its step
    METHODS process IMPORTING i_actions       TYPE zcl_prc_test_commit_proc=>tt_actions
                    RETURNING VALUE(r_result) TYPE ty_result.
    METHODS assert_successful IMPORTING i_result TYPE ty_result.
    METHODS assert_finding    IMPORTING i_result TYPE ty_result.
    METHODS assert_failed     IMPORTING i_result TYPE ty_result.
    METHODS delete_data.
ENDCLASS.


CLASS ltc_engine IMPLEMENTATION.

  METHOD setup.
    action = zcl_prc_test_commit_proc=>co_action.
    delete_data( ).
  ENDMETHOD.


  METHOD teardown.
    delete_data( ).
  ENDMETHOD.


  METHOD delete_data.
    ROLLBACK ENTITIES.
    zcl_prc_test_proc_fixture=>delete_own_data( zcl_prc_test_commit_proc=>co_process_name ).
    DELETE FROM zprc_run         WHERE uuid = @run_uuid.
    DELETE FROM zprc_test_bgpf   WHERE id   = @zcl_prc_test_commit_proc=>co_marker_id.
    DELETE FROM zprc_test_raperr WHERE text = @zcl_prc_test_commit_proc=>co_rap_text.
    COMMIT WORK.
  ENDMETHOD.


  METHOD process.
    zcl_prc_processing_api=>get_instance( )->create_and_process(
        VALUE #( ( processedObject  = object_id
                   runUUID          = run_uuid
                   processName      = zcl_prc_test_commit_proc=>co_process_name
                   factoryClassName = zcl_prc_test_commit_proc=>co_class_name
                   payloadJson      = zcl_prc_test_commit_proc=>payload( i_actions ) ) ) ).

    SELECT SINGLE state, retry_count, retry_datetime, latest_step_uuid
      FROM zprc_proc_object
      WHERE process_name            = @zcl_prc_test_commit_proc=>co_process_name
        AND ext_processed_object_id = @object_id
      INTO @DATA(object).
    cl_abap_unit_assert=>assert_subrc( msg = 'Object exists' ).

    SELECT * FROM zprc_proc_msg
      WHERE processed_step_uuid = @object-latest_step_uuid
      INTO TABLE @DATA(messages).

    SELECT SINGLE @abap_true FROM zprc_test_bgpf
      WHERE id = @zcl_prc_test_commit_proc=>co_marker_id
      INTO @r_result-marker_saved.

    r_result-state          = object-state.
    r_result-retry_count    = object-retry_count.
    r_result-retry_datetime = object-retry_datetime.
    r_result-header         = VALUE #( messages[ is_header = abap_true ] OPTIONAL ).
    r_result-warnings       = REDUCE #( INIT count = 0
                                        FOR message IN messages
                                        WHERE ( msgid = 'ZPRC_PROCESS_MESSAGE' AND msgno = '036' AND msgty = 'W' )
                                        NEXT count = count + 1 ).
  ENDMETHOD.


  METHOD assert_successful.
    cl_abap_unit_assert=>assert_equals( act = i_result-state exp = zif_prc_process=>co_finished ).
    cl_abap_unit_assert=>assert_initial( act = i_result-retry_count msg = 'No retry' ).
    cl_abap_unit_assert=>assert_initial( act = i_result-retry_datetime msg = 'No retry' ).
    cl_abap_unit_assert=>assert_equals( act = i_result-header-msgid exp = 'ZPRC_TEST_PROC' msg = 'Header' ).
    cl_abap_unit_assert=>assert_equals( act = i_result-header-msgno exp = '002' msg = 'Header' ).
    cl_abap_unit_assert=>assert_equals( act = i_result-header-msgty exp = 'S' msg = 'Header' ).
  ENDMETHOD.


  METHOD assert_finding.
    cl_abap_unit_assert=>assert_equals( act = i_result-state exp = zif_prc_process=>co_start ).
    cl_abap_unit_assert=>assert_equals( act = i_result-header-msgid exp = 'ZPRC_TEST_PROC' msg = 'Header' ).
    cl_abap_unit_assert=>assert_equals( act = i_result-header-msgno exp = '004' msg = 'Header' ).
    cl_abap_unit_assert=>assert_equals( act = i_result-header-msgty exp = 'E' msg = 'Header' ).
  ENDMETHOD.


  METHOD assert_failed.
    cl_abap_unit_assert=>assert_equals( act = i_result-state exp = zif_prc_process=>co_start ).
    cl_abap_unit_assert=>assert_equals( act = i_result-retry_count exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = i_result-header-msgty exp = 'E' msg = 'The error stays the header' ).
  ENDMETHOD.


  METHOD no_commit.
    " No commit in the transition
    DATA(result) = process( VALUE #( ( action-change ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 0 ).
  ENDMETHOD.


  METHOD commit_work.
    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_work ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD commit_and_wait.
    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_and_wait ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD commit_bapi.
    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_bapi ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD commit_entities.
    DATA(result) = process( VALUE #( ( action-rap_change ) ( action-commit_entities ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD two_commits.
    " One warning per step
    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_work ) ( action-commit_bapi ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD commit_then_rollback.
    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_work ) ( action-rollback ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD commit_then_finding.
    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_work ) ( action-finding ) ) ).

    assert_finding( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD commit_then_error.
    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_work ) ( action-error ) ) ).

    assert_failed( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD commit_then_exception.
    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_work ) ( action-exception ) ) ).

    assert_failed( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD commit_simulation.
    " Nothing is committed
    DATA(result) = process( VALUE #( ( action-rap_change ) ( action-commit_simulation ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 0 ).
  ENDMETHOD.


  METHOD empty_rap_buffer.
    " COMMIT ENTITIES without changes is no commit
    DATA(result) = process( VALUE #( ( action-commit_entities ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 0 ).
  ENDMETHOD.


  METHOD database_commit.
    " Known limit: not detected
    DATA(result) = process( VALUE #( ( action-change ) ( action-database_commit ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 0 ).
  ENDMETHOD.


  METHOD wait.
    " Known limit: not detected
    DATA(result) = process( VALUE #( ( action-change ) ( action-wait ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 0 ).
  ENDMETHOD.


  METHOD remote_call.
    " Known limit: not detected
    DATA(result) = process( VALUE #( ( action-change ) ( action-remote_call ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 0 ).
  ENDMETHOD.


  METHOD change_before_stays.
    " What the warning is about: the step fails, the change is saved
    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_work ) ( action-error ) ) ).
    cl_abap_unit_assert=>assert_true( act = result-marker_saved msg = 'Change before the commit' ).
  ENDMETHOD.


  METHOD change_after_rolled_back.
    DATA(result) = process( VALUE #( ( action-commit_work ) ( action-change ) ( action-error ) ) ).
    cl_abap_unit_assert=>assert_false( act = result-marker_saved msg = 'Change after the commit' ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
  ENDMETHOD.


  METHOD simulation_run.
    run_uuid = xco_cp=>uuid( )->value.
    INSERT zprc_run FROM @( VALUE #( uuid             = run_uuid
                                     app_name         = zcl_prc_test_proc_fixture=>co_application_name
                                     job_name         = 'PRC_COMMIT_TEST'
                                     execution_status = zif_prc_run=>co_execution_status-started
                                     created_by       = sy-uname
                                     simulation       = abap_true ) ).
    COMMIT WORK.

    DATA(result) = process( VALUE #( ( action-change ) ( action-commit_work ) ) ).

    assert_successful( result ).
    cl_abap_unit_assert=>assert_equals( act = result-warnings exp = 1 ).
    cl_abap_unit_assert=>assert_true( act = result-marker_saved msg = 'Saved in spite of the simulation' ).
  ENDMETHOD.

ENDCLASS.
