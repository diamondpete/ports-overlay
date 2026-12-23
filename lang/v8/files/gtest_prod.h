// Installed with V8's internal headers in place of the forwarder to
// googletest's gtest_prod.h: all they use of it is FRIEND_TEST, defined here
// as googletest does, so that their embedders need no googletest.
#ifndef V8_INTERNAL_GTEST_PROD_H_
#define V8_INTERNAL_GTEST_PROD_H_

#define FRIEND_TEST(test_case_name, test_name) \
  friend class test_case_name##_##test_name##_Test

#endif  // V8_INTERNAL_GTEST_PROD_H_
