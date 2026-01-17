#!/bin/bash

# Directory
script_dir="$(dirname "$(readlink -f "$0")")"

# Build directory
build_dir="${script_dir}/build"

# Get the requirements
get_requirements() {

    # Get the dependencies for the kernel
    cd ${script_dir}/kernel
    sh ./get-deps.sh

    # Build the dependencies for the bootloader
    cd ${script_dir}
    git clone https://github.com/limine-bootloader/limine.git --branch=v9.x-binary --depth=1
    make -C limine \
        CC="cc" \
        CFLAGS="-g -O2 -pipe" \
        CPPFLAGS="" \
        LDFLAGS="" \
        LIBS="" 

}

kernel_build() {

    mkdir -p "${build_dir}/iso/boot/limine"

    kernel_objs=()

    # Assemble all the nasm files
    for file in $(find ${script_dir}/src/ -name "*.asm"); do

        # Determine if the file is in the hal directory
        if echo $file | grep -q "^${script_dir}/src/hal/"; then
            obj="${build_dir}/hal_$(basename "${file%.asm}.o")"
        else
            obj="${build_dir}/$(basename "${file%.asm}.o")"
        fi
        
        nasm -f elf64 -Wall "$file" -o "$obj"
        kernel_objs+=("$obj")
        echo "Assembled : $file"
    done

    echo "\n"

    # Compile all the C files
    for file in $(find ${script_dir}/src/ -name "*.c"); do
        base=$(basename "${file%.c}")

        # Determine if the file is in the hal directory
        if echo $file | grep -q "^${script_dir}/src/hal/"; then
            obj="${build_dir}/hal_${base}.o"
        else
            obj="${build_dir}/${base}.o"
        fi

        x86_64-elf-gcc \
            -ffreestanding -m64 -march=x86-64 \
            -mno-80387 -mno-mmx -mno-sse -mno-sse2 -mno-red-zone \
            -mcmodel=kernel \
            -Wall -Wextra -std=gnu11 \
            -nostdinc \
            -fno-stack-protector -fno-stack-check -fno-PIC \
            -ffunction-sections -fdata-sections \
            -I "${script_dir}/src/freestnd-c-hdrs" \
            -I "${script_dir}/src/core/include" \
            -I "${script_dir}/src/hal/include" \
            -I "${script_dir}/src/include" \
            -g -O2 -pipe \
            -c "$file" -o "$obj"

        kernel_objs+=("$obj")
        echo "Compiled $file"
    done


    # Link all the object files
    x86_64-elf-ld --build-id=none -nostdlib -static -z max-page-size=0x1000 -T ${script_dir}/src/linker.ld -o ${build_dir}/kernel.elf "${kernel_objs[@]}" -g

    echo "\n"
}

prepare_iso() {
    mkdir -p "${build_dir}/iso/boot/limine"
    mkdir -p "${build_dir}/iso/EFI/BOOT"
    cp "${script_dir}/limine/limine-bios-cd.bin" "${build_dir}/iso/boot/limine/"
    cp "${script_dir}/limine/limine-uefi-cd.bin" "${build_dir}/iso/boot/limine/"
    cp "${script_dir}/limine/limine-bios.sys" "${build_dir}/iso/boot/limine/"
    cp "${script_dir}/limine/BOOTX64.efi" "${build_dir}/iso/EFI/BOOT/"
    cp "${build_dir}/limine.conf" "${build_dir}/iso/boot/limine/"
    cp "${build_dir}/kernel.elf" "${build_dir}/iso/boot/kernel.elf"
}

make_iso() {
    xorriso -as mkisofs -R -r -J \
        -b boot/limine/limine-bios-cd.bin \
        -no-emul-boot -boot-load-size 4 -boot-info-table \
        --efi-boot boot/limine/limine-uefi-cd.bin \
        -efi-boot-part --efi-boot-image --protective-msdos-label \
        ./build/iso -o os.iso
}

clean() {
    rm ${script_dir}/build/*.o ${script_dir}/build/*.elf
    rm -r ${script_dir}/build/iso
}



# Build main process

# get_requirements
clean
kernel_build
prepare_iso
make_iso
echo "ISO image created at ${script_dir}/build/os.iso"