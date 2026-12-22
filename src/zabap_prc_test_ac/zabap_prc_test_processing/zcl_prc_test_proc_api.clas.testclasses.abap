"! Creating objects through the processing API: only create, create and process.
CLASS ltc_create DEFINITION FINAL
  FOR TESTING RISK LEVEL HARMLESS DURATION SHORT.

  PRIVATE SECTION.
    CONSTANTS co_external_id TYPE c LENGTH 10 VALUE 'APICREATE1'.

    METHODS setup.
    METHODS teardown.
    METHODS derived_fields_are_set      FOR TESTING.
    METHODS create_does_not_commit      FOR TESTING.
    METHODS create_and_process_commits  FOR TESTING.
    METHODS class_of_other_process      FOR TESTING.
    METHODS class_without_name          FOR TESTING.
    METHODS broken_class_is_created     FOR TESTING.

    METHODS to_create RETURNING VALUE(r_objects) TYPE zcl_prc_processing_api=>tt_create_processed_objects.
ENDCLASS.


CLASS ltc_create IMPLEMENTATION.

  METHOD setup.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
  ENDMETHOD.


  METHOD teardown.
    ROLLBACK WORK.
    zcl_prc_test_proc_fixture=>delete_own_data( ).
  ENDMETHOD.


  METHOD to_create.
    r_objects = VALUE #( ( processName      = zcl_prc_test_proc_fixture=>co_process_name
                           factoryClassName = zcl_prc_test_proc_fixture=>co_factory
                           processedObject  = co_external_id ) ).
  ENDMETHOD.


  METHOD derived_fields_are_set.
    zcl_prc_processing_api=>get_instance( )->create( to_create( ) ).
    COMMIT WORK.

    SELECT SINGLE State, StepTotal, CreatedBy, CreatedAt, LastChangedAt, LocalLastChangedAt
      FROM zr_prc_processedobject WITH PRIVILEGED ACCESS
      WHERE ProcessName               = @zcl_prc_test_proc_fixture=>co_process_name
        AND ExternalProcessedObjectID = @co_external_id
      INTO @DATA(object).

    cl_abap_unit_assert=>assert_subrc( msg = 'Object created' ).
    cl_abap_unit_assert=>assert_equals( act = object-State exp = zif_prc_process=>co_start ).
    " Derived by the DB writer from the transitions of the process class (longest path)
    cl_abap_unit_assert=>assert_equals( act = object-StepTotal exp = 3 msg = 'StepTotal derived as for the BO' ).
    cl_abap_unit_assert=>assert_not_initial( act = object-CreatedBy          msg = 'CreatedBy' ).
    cl_abap_unit_assert=>assert_not_initial( act = object-CreatedAt          msg = 'CreatedAt' ).
    cl_abap_unit_assert=>assert_not_initial( act = object-LastChangedAt      msg = 'LastChangedAt' ).
    cl_abap_unit_assert=>assert_not_initial( act = object-LocalLastChangedAt msg = 'LocalLastChangedAt (ETag)' ).
  ENDMETHOD.


  METHOD create_does_not_commit.
    " The caller's LUW decides: after a rollback nothing is left
    zcl_prc_processing_api=>get_instance( )->create( to_create( ) ).
    ROLLBACK WORK.

    SELECT SINGLE @abap_true FROM zr_prc_processedobject WITH PRIVILEGED ACCESS
      WHERE ProcessName               = @zcl_prc_test_proc_fixture=>co_process_name
        AND ExternalProcessedObjectID = @co_external_id
      INTO @DATA(exists).
    cl_abap_unit_assert=>assert_initial( act = exists msg = 'Not committed by the API' ).
  ENDMETHOD.


  METHOD create_and_process_commits.
    " Processing needs committed objects (own step sessions): committed and processed
    zcl_prc_processing_api=>get_instance( )->create_and_process( to_create( ) ).
    ROLLBACK WORK.

    SELECT SINGLE LatestStepUUID FROM zr_prc_processedobject WITH PRIVILEGED ACCESS
      WHERE ProcessName               = @zcl_prc_test_proc_fixture=>co_process_name
        AND ExternalProcessedObjectID = @co_external_id
      INTO @DATA(latest_step).
    cl_abap_unit_assert=>assert_subrc( msg = 'Committed by the API' ).
    cl_abap_unit_assert=>assert_not_initial( act = latest_step msg = 'Processed (at least one step)' ).
  ENDMETHOD.


  METHOD class_of_other_process.
    " One wrong object in the list: nothing is created
    DATA(objects) = VALUE zcl_prc_processing_api=>tt_create_processed_objects(
        BASE to_create( )
        ( processName      = zcl_prc_test_proc_fixture=>co_process_name
          factoryClassName = zcl_prc_test_sim_proc=>co_class_name
          processedObject  = co_external_id ) ).
    TRY.
        zcl_prc_processing_api=>get_instance( )->create( objects ).
        cl_abap_unit_assert=>fail( msg = 'Class of another process accepted' ).
      CATCH zcx_prc_process_definition INTO DATA(error).
        cl_abap_unit_assert=>assert_equals( act = error->if_t100_message~t100key-msgid exp = 'ZPRC_PROCESS_MESSAGE' ).
        cl_abap_unit_assert=>assert_equals( act = error->if_t100_message~t100key-msgno exp = '032' ).
    ENDTRY.

    SELECT SINGLE @abap_true FROM zr_prc_processedobject WITH PRIVILEGED ACCESS
      WHERE ProcessName               = @zcl_prc_test_proc_fixture=>co_process_name
        AND ExternalProcessedObjectID = @co_external_id
      INTO @DATA(exists).
    cl_abap_unit_assert=>assert_initial( act = exists msg = 'Nothing created' ).
  ENDMETHOD.


  METHOD class_without_name.
    " The object is processed as usual; the warning is a message of the object, not of a step
    zcl_prc_processing_api=>get_instance( )->create_and_process(
        VALUE #( ( processName      = zcl_prc_test_proc_fixture=>co_process_name
                   factoryClassName = zcl_prc_test_noname_proc=>co_class_name
                   processedObject  = co_external_id ) ) ).

    SELECT SINGLE UUID, State, RetryCount, MessageSeverity, StepCounter
      FROM zi_prc_processedobject WITH PRIVILEGED ACCESS
      WHERE ProcessName               = @zcl_prc_test_proc_fixture=>co_process_name
        AND ExternalProcessedObjectID = @co_external_id
      INTO @DATA(object).
    cl_abap_unit_assert=>assert_equals( act = object-State exp = zif_prc_process=>co_finished ).
    cl_abap_unit_assert=>assert_equals( act = object-MessageSeverity exp = 'S' msg = 'Header of the step' ).
    cl_abap_unit_assert=>assert_equals( act = object-StepCounter exp = 1 ).
    cl_abap_unit_assert=>assert_initial( act = object-RetryCount msg = 'No retry' ).

    " As the app reads it: additional messages of the object
    SELECT \_AdditionalMessages-MessageNumber,
           \_AdditionalMessages-MessageSeverity,
           \_AdditionalMessages-MessageVariable1,
           \_AdditionalMessages-ProcessedStepUUID
      FROM zr_prc_processedobjecttp WITH PRIVILEGED ACCESS
      WHERE UUID = @object-UUID
      INTO TABLE @DATA(messages).
    cl_abap_unit_assert=>assert_equals( act = lines( messages ) exp = 1 msg = 'One warning per object' ).
    cl_abap_unit_assert=>assert_equals( act = messages[ 1 ]-MessageNumber exp = '033' ).
    cl_abap_unit_assert=>assert_equals( act = messages[ 1 ]-MessageSeverity exp = 'W' ).
    cl_abap_unit_assert=>assert_equals( act = messages[ 1 ]-MessageVariable1 exp = zcl_prc_test_noname_proc=>co_class_name ).
    cl_abap_unit_assert=>assert_initial( act = messages[ 1 ]-ProcessedStepUUID msg = 'No step' ).
  ENDMETHOD.


  METHOD broken_class_is_created.
    " A class that cannot be loaded does not lose the object: its first step fails visibly
    zcl_prc_processing_api=>get_instance( )->create(
        VALUE #( ( processName      = zcl_prc_test_proc_fixture=>co_process_name
                   factoryClassName = 'ZCL_PRC_DOES_NOT_EXIST'
                   processedObject  = co_external_id ) ) ).

    SELECT SINGLE @abap_true FROM zr_prc_processedobject WITH PRIVILEGED ACCESS
      WHERE ProcessName               = @zcl_prc_test_proc_fixture=>co_process_name
        AND ExternalProcessedObjectID = @co_external_id
      INTO @DATA(exists).
    cl_abap_unit_assert=>assert_true( act = exists msg = 'Created although the class cannot be loaded' ).
  ENDMETHOD.

ENDCLASS.
