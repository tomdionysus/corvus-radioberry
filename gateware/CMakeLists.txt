# SPDX-License-Identifier: GPL-2.0-or-later
#
# Installs the prebuilt gateware images (images/, built with tools/build.sh
# and committed). Each goes to the shared gateware directory, which rbprobe
# reads, and into the firmware directory, from which the driver loads the
# one for its board.

set(RADIOBERRY_GATEWARE_DIR ${CMAKE_INSTALL_FULL_DATADIR}/radioberry/gateware)

# The Debian package turns this off: its install script links the images
# into /usr/lib/firmware instead.
option(RADIOBERRY_INSTALL_FIRMWARE "Install the images into RADIOBERRY_FIRMWARE_DIR" ON)

foreach(image IN ITEMS rpi4-i2s rpi5-pio)
    # 10CL025 radioberry-<image>.rbf, 10CL016 radioberry-<image>-cl016.rbf:
    # the driver tries the first and falls back to the second.
    foreach(fpga IN ITEMS CL025 CL016)
        if(fpga STREQUAL CL016)
            set(_name radioberry-${image}-cl016.rbf)
        else()
            set(_name radioberry-${image}.rbf)
        endif()
        set(_file ${CMAKE_CURRENT_SOURCE_DIR}/images/${image}/${fpga}/${_name})
        install(FILES ${_file} DESTINATION ${RADIOBERRY_GATEWARE_DIR}/${image}/${fpga})
        if(RADIOBERRY_INSTALL_FIRMWARE)
            install(FILES ${_file} DESTINATION ${RADIOBERRY_FIRMWARE_DIR})
        endif()
    endforeach()
endforeach()
