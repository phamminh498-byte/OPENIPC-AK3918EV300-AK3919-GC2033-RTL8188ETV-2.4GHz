#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <sys/select.h>
#include <linux/videodev2.h>
#include "jpeglib.h"

struct buf_t {
    void *start;
    size_t length;
};

static int vfd = -1;
static struct buf_t bufs[8];
static int W = 480, H = 360, Q = 60, PORT = 8080;
static uint8_t *u_plane = NULL, *v_plane = NULL, *frame_copy = NULL;
static unsigned char *jout = NULL;
static unsigned long jlen = 0;

static int send_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    while (len > 0) {
        ssize_t n = send(fd, p, len, MSG_NOSIGNAL);
        if (n <= 0) return -1;
        p += n;
        len -= (size_t)n;
    }
    return 0;
}

static int init_camera(void) {
    vfd = open("/dev/video0", O_RDWR);
    if (vfd < 0) { perror("open /dev/video0"); return -1; }

    struct v4l2_format fmt;
    memset(&fmt, 0, sizeof(fmt));
    fmt.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    fmt.fmt.pix.width = W;
    fmt.fmt.pix.height = H;
    fmt.fmt.pix.pixelformat = V4L2_PIX_FMT_NV12;
    fmt.fmt.pix.field = V4L2_FIELD_NONE;
    if (ioctl(vfd, VIDIOC_S_FMT, &fmt) < 0) { perror("VIDIOC_S_FMT"); return -1; }
    W = fmt.fmt.pix.width;
    H = fmt.fmt.pix.height;
    fprintf(stderr, "S_FMT ok: %dx%d field=%d size=%u\n", W, H, fmt.fmt.pix.field, fmt.fmt.pix.sizeimage);

    struct v4l2_requestbuffers req;
    memset(&req, 0, sizeof(req));
    req.count = 4;
    req.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    req.memory = V4L2_MEMORY_MMAP;
    if (ioctl(vfd, VIDIOC_REQBUFS, &req) < 0) { perror("VIDIOC_REQBUFS"); return -1; }

    for (unsigned i = 0; i < req.count && i < 8; i++) {
        struct v4l2_buffer b;
        memset(&b, 0, sizeof(b));
        b.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
        b.memory = V4L2_MEMORY_MMAP;
        b.index = i;
        b.field = V4L2_FIELD_NONE;
        if (ioctl(vfd, VIDIOC_QUERYBUF, &b) < 0) { perror("VIDIOC_QUERYBUF"); return -1; }
        bufs[i].length = b.length;
        bufs[i].start = mmap(NULL, b.length, PROT_READ | PROT_WRITE, MAP_SHARED, vfd, b.m.offset);
        if (bufs[i].start == MAP_FAILED) { perror("mmap"); return -1; }
        if (ioctl(vfd, VIDIOC_QBUF, &b) < 0) { perror("VIDIOC_QBUF"); return -1; }
    }

    enum v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    if (ioctl(vfd, VIDIOC_STREAMON, &type) < 0) { perror("VIDIOC_STREAMON"); return -1; }

    u_plane = malloc((size_t)(W / 2) * (H / 2));
    v_plane = malloc((size_t)(W / 2) * (H / 2));
    frame_copy = malloc((size_t)W * H * 3 / 2);
    return (u_plane && v_plane && frame_copy) ? 0 : -1;
}

static int encode_nv12_fast(const uint8_t *nv12) {
    /* De-interleave UV plane (tiny: W*H/4 bytes) */
    const uint8_t *uv = nv12 + W * H;
    int uv_cnt = (W / 2) * (H / 2);
    for (int i = 0; i < uv_cnt; i++) {
        v_plane[i] = uv[i * 2];
        u_plane[i] = uv[i * 2 + 1];
    }

    struct jpeg_compress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&cinfo);

    if (jout) { free(jout); jout = NULL; jlen = 0; }
    jpeg_mem_dest(&cinfo, &jout, &jlen);

    cinfo.image_width = W;
    cinfo.image_height = H;
    cinfo.input_components = 3;
    cinfo.in_color_space = JCS_YCbCr;
    jpeg_set_defaults(&cinfo);
    jpeg_set_quality(&cinfo, Q, TRUE);
    cinfo.dct_method = JDCT_IFAST;
    cinfo.raw_data_in = TRUE;
    cinfo.comp_info[0].h_samp_factor = 2;
    cinfo.comp_info[0].v_samp_factor = 2;
    cinfo.comp_info[1].h_samp_factor = 1;
    cinfo.comp_info[1].v_samp_factor = 1;
    cinfo.comp_info[2].h_samp_factor = 1;
    cinfo.comp_info[2].v_samp_factor = 1;

    jpeg_start_compress(&cinfo, TRUE);

    JSAMPROW y_rows[16], u_rows[8], v_rows[8];
    JSAMPARRAY planes[3] = { y_rows, u_rows, v_rows };
    for (int y = 0; y < H; y += 16) {
        for (int i = 0; i < 16; i++)
            y_rows[i] = (JSAMPROW)(nv12 + (y + i < H ? y + i : H - 1) * W);
        for (int i = 0; i < 8; i++) {
            int cy = (y / 2) + i;
            if (cy >= H / 2) cy = H / 2 - 1;
            u_rows[i] = u_plane + cy * (W / 2);
            v_rows[i] = v_plane + cy * (W / 2);
        }
        jpeg_write_raw_data(&cinfo, planes, 16);
    }

    jpeg_finish_compress(&cinfo);
    jpeg_destroy_compress(&cinfo);
    return (jlen > 0) ? 0 : -1;
}

static int grab_jpeg(void) {
    struct v4l2_buffer b;
    memset(&b, 0, sizeof(b));
    b.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
    b.memory = V4L2_MEMORY_MMAP;
    b.field = V4L2_FIELD_NONE;
    if (ioctl(vfd, VIDIOC_DQBUF, &b) < 0) return -1;
    memcpy(frame_copy, bufs[b.index].start, (size_t)W * H * 3 / 2);
    b.field = V4L2_FIELD_NONE;
    ioctl(vfd, VIDIOC_QBUF, &b);
    return encode_nv12_fast(frame_copy);
}

static void close_camera(void) {
    if (vfd >= 0) {
        enum v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
        ioctl(vfd, VIDIOC_STREAMOFF, &type);
        for (int i = 0; i < 8; i++) {
            if (bufs[i].start && bufs[i].start != MAP_FAILED) {
                munmap(bufs[i].start, bufs[i].length);
                bufs[i].start = NULL;
            }
        }
        close(vfd);
        vfd = -1;
    }
}

int main(int argc, char **argv) {
    signal(SIGPIPE, SIG_IGN);
    for (int i = 1; i + 1 < argc; i += 2) {
        if (!strcmp(argv[i], "-w")) W = atoi(argv[i + 1]);
        else if (!strcmp(argv[i], "-h")) H = atoi(argv[i + 1]);
        else if (!strcmp(argv[i], "-q")) Q = atoi(argv[i + 1]);
        else if (!strcmp(argv[i], "-p")) PORT = atoi(argv[i + 1]);
    }
    fprintf(stderr, "FPV_MJPG_FAST: %dx%d NV12->IFAST q=%d port=%d\n", W, H, Q, PORT);

    int sfd = socket(AF_INET, SOCK_STREAM, 0);
    int opt = 1;
    setsockopt(sfd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = INADDR_ANY;
    addr.sin_port = htons(PORT);
    if (bind(sfd, (struct sockaddr *)&addr, sizeof(addr)) < 0) { perror("bind"); return 1; }
    listen(sfd, 4);
    fprintf(stderr, "FPV_MJPG_FAST: listening on :%d\n", PORT);

    while (1) {
        int cfd = accept(sfd, NULL, NULL);
        if (cfd < 0) continue;
        int nd = 1;
        setsockopt(cfd, IPPROTO_TCP, TCP_NODELAY, &nd, sizeof(nd));
        char req[512];
        ssize_t n = recv(cfd, req, sizeof(req) - 1, 0);
        if (n <= 0) { close(cfd); continue; }
        req[n] = 0;

        if (strstr(req, "GET /snap.jpg")) {
            if (init_camera() == 0) {
                for (int i = 0; i < 6; i++) grab_jpeg();
                char hdr[256];
                int hl = snprintf(hdr, sizeof(hdr),
                    "HTTP/1.0 200 OK\r\nContent-Type: image/jpeg\r\nContent-Length: %lu\r\nCache-Control: no-cache\r\n\r\n",
                    jlen);
                send_all(cfd, hdr, hl);
                send_all(cfd, jout, jlen);
                close_camera();
            }
            close(cfd);
        } else if (strstr(req, "GET /stream")) {
            const char *hdr = "HTTP/1.0 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=frame\r\nCache-Control: no-cache\r\n\r\n";
            if (init_camera() == 0) {
                for (int i = 0; i < 4; i++) grab_jpeg();
                if (send_all(cfd, hdr, strlen(hdr)) == 0) {
                    while (1) {
                        if (grab_jpeg() < 0) break;
                        char ph[128];
                        int pl = snprintf(ph, sizeof(ph), "--frame\r\nContent-Type: image/jpeg\r\nContent-Length: %lu\r\n\r\n", jlen);
                        if (send_all(cfd, ph, pl) < 0) break;
                        if (send_all(cfd, jout, jlen) < 0) break;
                        if (send_all(cfd, "\r\n", 2) < 0) break;
                    }
                }
                close_camera();
            }
            close(cfd);
        } else {
            const char *html =
                "HTTP/1.0 200 OK\r\nContent-Type: text/html\r\n\r\n"
                "<html><body style='margin:0;background:#000;text-align:center'>"
                "<img src='/stream' style='width:100vw;height:100vh;object-fit:contain'/>"
                "</body></html>";
            send_all(cfd, html, strlen(html));
            close(cfd);
        }
    }
    return 0;
}
