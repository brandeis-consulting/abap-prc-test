"! Rows as the apps read them; objects and runs come from doubles.
CLASS ltc_name_text DEFINITION FINAL FOR TESTING RISK LEVEL HARMLESS DURATION SHORT.
  PRIVATE SECTION.
    TYPES ty_text TYPE c LENGTH 60.
    TYPES: BEGIN OF ty_object,
             factoryclassname TYPE zprc_process_impl_class,
             state            TYPE zprc_state,
           END OF ty_object,
           tt_objects TYPE STANDARD TABLE OF ty_object WITH EMPTY KEY,
           BEGIN OF ty_object_text,
             processnametext TYPE ty_text,
             statetext       TYPE ty_text,
           END OF ty_object_text,
           tt_object_texts TYPE STANDARD TABLE OF ty_object_text WITH EMPTY KEY.
    TYPES: BEGIN OF ty_step,
             processedobjectuuid TYPE sysuuid_x16,
             startstate          TYPE zprc_state,
             endstate            TYPE zprc_state,
           END OF ty_step,
           tt_steps TYPE STANDARD TABLE OF ty_step WITH EMPTY KEY,
           BEGIN OF ty_step_text,
             startstatetext TYPE ty_text,
             endstatetext   TYPE ty_text,
           END OF ty_step_text,
           tt_step_texts TYPE STANDARD TABLE OF ty_step_text WITH EMPTY KEY.
    TYPES: BEGIN OF ty_message,
             processname TYPE zprc_process_name,
           END OF ty_message,
           tt_messages TYPE STANDARD TABLE OF ty_message WITH EMPTY KEY,
           BEGIN OF ty_message_text,
             processnametext TYPE ty_text,
           END OF ty_message_text,
           tt_message_texts TYPE STANDARD TABLE OF ty_message_text WITH EMPTY KEY.
    TYPES: BEGIN OF ty_run,
             applicationname TYPE zprc_run_app_name,
           END OF ty_run,
           tt_runs TYPE STANDARD TABLE OF ty_run WITH EMPTY KEY,
           BEGIN OF ty_run_text,
             applicationnametext TYPE ty_text,
           END OF ty_run_text,
           tt_run_texts TYPE STANDARD TABLE OF ty_run_text WITH EMPTY KEY.

    CONSTANTS co_process       TYPE zprc_process_impl_class VALUE zcl_prc_test_name_text_proc=>co_class_name.
    CONSTANTS co_unknown_class TYPE zprc_process_impl_class VALUE 'ZCL_PRC_DOES_NOT_EXIST'.
    CONSTANTS co_object_uuid   TYPE sysuuid_x16             VALUE 'A1000000000000000000000000000001'.
    " Runs, by the kind of class stored with them
    CONSTANTS co_run_without_class TYPE zprc_run_app_name VALUE 'TEST_NO_CLASS'.
    CONSTANTS co_run_unknown_class TYPE zprc_run_app_name VALUE 'TEST_UNKNOWN_CLASS'.
    CONSTANTS co_run_no_run_job    TYPE zprc_run_app_name VALUE 'TEST_NO_RUN_JOB'.

    CLASS-DATA environment TYPE REF TO if_osql_test_environment.

    CLASS-METHODS class_setup.
    CLASS-METHODS class_teardown.

    METHODS object_with_texts        FOR TESTING.
    METHODS start_and_finished       FOR TESTING.
    METHODS class_without_methods    FOR TESTING.
    METHODS class_not_loadable       FOR TESTING.
    METHODS unknown_state            FOR TESTING.
    METHODS exception_of_consumer    FOR TESTING.
    METHODS long_text_is_cut_off     FOR TESTING.
    METHODS each_text_once           FOR TESTING.
    METHODS step_by_its_object       FOR TESTING.
    METHODS message_by_process_name  FOR TESTING.
    METHODS run_by_its_name          FOR TESTING.
    METHODS run_without_text         FOR TESTING.
    METHODS requested_fields         FOR TESTING.

    METHODS object_texts IMPORTING i_objects      TYPE tt_objects
                         RETURNING VALUE(r_texts) TYPE tt_object_texts.

    METHODS calculate IMPORTING i_rows  TYPE STANDARD TABLE
                      CHANGING  c_texts TYPE STANDARD TABLE.

    METHODS assert_requested IMPORTING i_entity TYPE string
                                       i_field  TYPE string.
ENDCLASS.


CLASS ltc_name_text IMPLEMENTATION.

  METHOD class_setup.
    DATA objects TYPE STANDARD TABLE OF zi_prc_processedobject WITH EMPTY KEY.
    DATA runs    TYPE STANDARD TABLE OF zi_prc_run WITH EMPTY KEY.

    environment = cl_osql_test_environment=>create( VALUE #( ( 'ZI_PRC_PROCESSEDOBJECT' )
                                                             ( 'ZI_PRC_RUN' ) ) ).

    objects = VALUE #( ( uuid             = co_object_uuid
                         processname      = zcl_prc_test_name_text_proc=>co_process_name
                         factoryclassname = co_process ) ).
    environment->insert_test_data( objects ).

    " The newest run has no class: it has not started yet
    runs = VALUE #( ( uuid            = 'B1000000000000000000000000000001'
                      applicationname = zcl_prc_test_name_text_job=>co_application_name
                      jobstart        = '20260101120000'
                      jobclassname    = zcl_prc_test_name_text_job=>co_class_name )
                    ( uuid            = 'B1000000000000000000000000000002'
                      applicationname = zcl_prc_test_name_text_job=>co_application_name
                      jobstart        = '20260102120000' )
                    ( uuid            = 'B1000000000000000000000000000003'
                      applicationname = co_run_without_class )
                    ( uuid            = 'B1000000000000000000000000000004'
                      applicationname = co_run_unknown_class
                      jobclassname    = co_unknown_class )
                    ( uuid            = 'B1000000000000000000000000000005'
                      applicationname = co_run_no_run_job
                      jobclassname    = co_process ) ).
    environment->insert_test_data( runs ).
  ENDMETHOD.

  METHOD class_teardown.
    environment->destroy( ).
  ENDMETHOD.

  METHOD object_with_texts.
    DATA(texts) = object_texts( VALUE #( ( factoryclassname = co_process
                                           state            = zcl_prc_test_name_text_proc=>co_state-with_text ) ) ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_prc_test_name_text_proc=>co_process_text
                                        act = texts[ 1 ]-processnametext ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_prc_test_name_text_proc=>co_state_text
                                        act = texts[ 1 ]-statetext ).
  ENDMETHOD.

  METHOD start_and_finished.
    " Texts of ABAP-PRC, also for a class that cannot be loaded
    DATA(texts) = object_texts( VALUE #( ( factoryclassname = co_process       state = zif_prc_process=>co_start )
                                         ( factoryclassname = co_unknown_class state = zif_prc_process=>co_finished ) ) ).
    MESSAGE ID 'ZPRC_PROCESS_MESSAGE' TYPE 'S' NUMBER '037' INTO DATA(start).
    MESSAGE ID 'ZPRC_PROCESS_MESSAGE' TYPE 'S' NUMBER '038' INTO DATA(finished).
    cl_abap_unit_assert=>assert_not_initial( start ).
    cl_abap_unit_assert=>assert_equals( exp = start    act = texts[ 1 ]-statetext ).
    cl_abap_unit_assert=>assert_equals( exp = finished act = texts[ 2 ]-statetext ).
  ENDMETHOD.

  METHOD class_without_methods.
    DATA(texts) = object_texts( VALUE #( ( factoryclassname = 'ZCL_PRC_TEST_NONAME_PROC'
                                           state            = 'ANY' ) ) ).
    cl_abap_unit_assert=>assert_initial( texts[ 1 ] ).
  ENDMETHOD.

  METHOD class_not_loadable.
    " Same path as a class with a syntax error; the next row still has its texts
    DATA(texts) = object_texts( VALUE #( ( factoryclassname = co_unknown_class state = 'ANY' )
                                         ( factoryclassname = co_process
                                           state            = zcl_prc_test_name_text_proc=>co_state-with_text ) ) ).
    cl_abap_unit_assert=>assert_initial( texts[ 1 ] ).
    cl_abap_unit_assert=>assert_not_initial( texts[ 2 ]-statetext ).
  ENDMETHOD.

  METHOD unknown_state.
    DATA(texts) = object_texts( VALUE #( ( factoryclassname = co_process
                                           state            = zcl_prc_test_name_text_proc=>co_state-unknown ) ) ).
    cl_abap_unit_assert=>assert_initial( texts[ 1 ]-statetext ).
    cl_abap_unit_assert=>assert_not_initial( texts[ 1 ]-processnametext ).
  ENDMETHOD.

  METHOD exception_of_consumer.
    DATA(texts) = object_texts( VALUE #( ( factoryclassname = co_process
                                           state            = zcl_prc_test_name_text_proc=>co_state-exception )
                                         ( factoryclassname = co_process
                                           state            = zcl_prc_test_name_text_proc=>co_state-with_text ) ) ).
    cl_abap_unit_assert=>assert_initial( texts[ 1 ]-statetext ).
    cl_abap_unit_assert=>assert_not_initial( texts[ 2 ]-statetext ).
  ENDMETHOD.

  METHOD long_text_is_cut_off.
    DATA(texts) = object_texts( VALUE #( ( factoryclassname = co_process
                                           state            = zcl_prc_test_name_text_proc=>co_state-long_text ) ) ).
    cl_abap_unit_assert=>assert_equals( exp = 60 act = strlen( texts[ 1 ]-statetext ) ).
  ENDMETHOD.

  METHOD each_text_once.
    " A state of its own: other tests may have requested the others already
    DATA(objects) = VALUE tt_objects( FOR i = 1 UNTIL i > 100
                                      ( factoryclassname = co_process state = 'ONCE' ) ).
    object_texts( VALUE #( ( factoryclassname = co_process ) ) ).
    zcl_prc_test_name_text_proc=>calls = 0.

    object_texts( objects ).
    object_texts( objects ).

    cl_abap_unit_assert=>assert_equals( exp = 1 act = zcl_prc_test_name_text_proc=>calls ).
  ENDMETHOD.

  METHOD step_by_its_object.
    DATA texts TYPE tt_step_texts.
    calculate( EXPORTING i_rows  = VALUE tt_steps(
                             ( processedobjectuuid = co_object_uuid
                               startstate          = zcl_prc_test_name_text_proc=>co_state-with_text )
                             ( processedobjectuuid = 'A1000000000000000000000000000009'
                               startstate          = zcl_prc_test_name_text_proc=>co_state-with_text ) )
               CHANGING  c_texts = texts ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_prc_test_name_text_proc=>co_state_text
                                        act = texts[ 1 ]-startstatetext ).
    cl_abap_unit_assert=>assert_initial( act = texts[ 1 ]-endstatetext
                                         msg = 'Failed step without end state' ).
    cl_abap_unit_assert=>assert_initial( act = texts[ 2 ]
                                         msg = 'Object not found' ).
  ENDMETHOD.

  METHOD message_by_process_name.
    DATA texts TYPE tt_message_texts.
    calculate( EXPORTING i_rows  = VALUE tt_messages(
                             ( processname = zcl_prc_test_name_text_proc=>co_process_name )
                             ( processname = 'TEST_NO_OBJECT' ) )
               CHANGING  c_texts = texts ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_prc_test_name_text_proc=>co_process_text
                                        act = texts[ 1 ]-processnametext ).
    cl_abap_unit_assert=>assert_initial( texts[ 2 ] ).
  ENDMETHOD.

  METHOD run_by_its_name.
    DATA texts TYPE tt_run_texts.
    calculate( EXPORTING i_rows  = VALUE tt_runs( ( applicationname = zcl_prc_test_name_text_job=>co_application_name ) )
               CHANGING  c_texts = texts ).
    cl_abap_unit_assert=>assert_equals( exp = zcl_prc_test_name_text_job=>co_text
                                        act = texts[ 1 ]-applicationnametext ).
  ENDMETHOD.

  METHOD run_without_text.
    DATA texts TYPE tt_run_texts.
    calculate( EXPORTING i_rows  = VALUE tt_runs( ( applicationname = co_run_without_class )
                                                  ( applicationname = co_run_unknown_class )
                                                  ( applicationname = co_run_no_run_job ) )
               CHANGING  c_texts = texts ).
    LOOP AT texts INTO DATA(text).
      cl_abap_unit_assert=>assert_initial( text ).
    ENDLOOP.
  ENDMETHOD.

  METHOD requested_fields.
    assert_requested( i_entity = `ZC_PRC_PROCESSEDOBJECTTP`  i_field = `FACTORYCLASSNAME` ).
    assert_requested( i_entity = `ZC_PRC_PROCESSEDOBJECTTP`  i_field = `STATE` ).
    assert_requested( i_entity = `ZC_PRC_PROCESSEDSTEPTP`    i_field = `PROCESSEDOBJECTUUID` ).
    assert_requested( i_entity = `ZC_PRC_MESSAGETP`          i_field = `PROCESSNAME` ).
    assert_requested( i_entity = `ZC_PRC_PROCESSEDMESSAGETP` i_field = `STARTSTATE` ).
    assert_requested( i_entity = `ZC_PRC_OBJECTFORMESSAGETP` i_field = `ENDSTATE` ).
    assert_requested( i_entity = `ZC_PRC_RUNTP`              i_field = `APPLICATIONNAME` ).
  ENDMETHOD.

  METHOD object_texts.
    calculate( EXPORTING i_rows  = i_objects
               CHANGING  c_texts = r_texts ).
  ENDMETHOD.

  METHOD calculate.
    CLEAR c_texts.
    DO lines( i_rows ) TIMES.
      INSERT INITIAL LINE INTO TABLE c_texts.
    ENDDO.
    TRY.
        CAST if_sadl_exit_calc_element_read( NEW zcl_prc_name_text( ) )->calculate(
          EXPORTING it_original_data           = i_rows
                    it_requested_calc_elements = VALUE #( )
          CHANGING  ct_calculated_data         = c_texts ).
      CATCH cx_root INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = error->get_text( ) ).
    ENDTRY.
  ENDMETHOD.

  METHOD assert_requested.
    DATA requested TYPE if_sadl_exit_calc_element_read=>tt_elements.
    TRY.
        CAST if_sadl_exit_calc_element_read( NEW zcl_prc_name_text( ) )->get_calculation_info(
          EXPORTING it_requested_calc_elements = VALUE #( )
                    iv_entity                  = i_entity
          IMPORTING et_requested_orig_elements = requested ).
      CATCH cx_root INTO DATA(error).
        cl_abap_unit_assert=>fail( msg = error->get_text( ) ).
    ENDTRY.
    cl_abap_unit_assert=>assert_true( act = xsdbool( line_exists( requested[ table_line = i_field ] ) )
                                      msg = |{ i_entity }: { i_field }| ).
  ENDMETHOD.
ENDCLASS.
