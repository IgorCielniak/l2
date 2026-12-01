/* build/l2c: main.c's compiler as a program (`l2c FILE.sl -o OUT`), built by
 * tools/build_l2_lib.sh from the library object. */
int l2_cli(int argc, char **argv);
void l2_cli_set_program(void);

int main(int argc, char **argv) {
    l2_cli_set_program();
    return l2_cli(argc, argv);
}
