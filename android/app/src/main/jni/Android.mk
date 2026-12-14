LOCAL_PATH := $(call my-dir)
include $(CLEAR_VARS)
LOCAL_MODULE := vinyltone
CORE := ../../../../../Sources
LOCAL_C_INCLUDES := $(LOCAL_PATH)/$(CORE)
LOCAL_SRC_FILES := bridge.c $(CORE)/VinylDSP.c $(CORE)/TubeStage.c
LOCAL_CFLAGS := -std=c11 -O3 -Wall -Wextra -Werror
LOCAL_LDLIBS := -lm
include $(BUILD_SHARED_LIBRARY)
