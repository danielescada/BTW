//! Run a single validated provider on a controlling PTY. The protocol never
//! evaluates shell source. Terminal input and output stay in memory.
use serde::Deserialize;
use std::{
    fs::File,
    io::{self, BufRead, Read, Write},
    os::{
        fd::{AsRawFd, FromRawFd},
        unix::process::{CommandExt, ExitStatusExt},
    },
    process::{Command, Stdio},
    thread,
};

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum Control {
    Input(String),
    Resize([u16; 2]),
}

fn dimensions([width, height]: [u16; 2]) -> libc::winsize {
    libc::winsize {
        ws_row: height.clamp(4, 250),
        ws_col: width.clamp(12, 500),
        ws_xpixel: 0,
        ws_ypixel: 0,
    }
}

fn pair(size: [u16; 2]) -> io::Result<(File, File)> {
    let (mut master, mut slave) = (-1, -1);
    // SAFETY: openpty initializes two new descriptors on success. Both are
    // transferred to File exactly once and never stored outside this process.
    unsafe {
        if libc::openpty(
            &mut master,
            &mut slave,
            std::ptr::null_mut(),
            std::ptr::null(),
            &dimensions(size),
        ) < 0
        {
            return Err(io::Error::last_os_error());
        }
        let files = (File::from_raw_fd(master), File::from_raw_fd(slave));
        for fd in [master, slave] {
            if libc::fcntl(fd, libc::F_SETFD, libc::FD_CLOEXEC) < 0 {
                return Err(io::Error::last_os_error());
            }
        }
        Ok(files)
    }
}

fn control(mut master: File, line: &str) -> io::Result<()> {
    match serde_json::from_str(line) {
        Ok(Control::Input(data)) => master.write_all(data.as_bytes()),
        Ok(Control::Resize(size)) => {
            // SAFETY: the descriptor remains live; the kernel copies the winsize.
            if unsafe { libc::ioctl(master.as_raw_fd(), libc::TIOCSWINSZ, &dimensions(size)) } < 0 {
                return Err(io::Error::last_os_error());
            }
            Ok(())
        }
        Err(_) => Ok(()),
    }
}

pub fn run(
    mut command: Command,
    size: [u16; 2],
    input: impl BufRead + Send + 'static,
    mut output: impl Write,
) -> io::Result<i32> {
    let (mut master, slave) = pair(size)?;
    command
        .env("TERM", "xterm-256color")
        .env("COLORTERM", "truecolor")
        .stdin(Stdio::from(slave.try_clone()?))
        .stdout(Stdio::from(slave.try_clone()?))
        .stderr(Stdio::from(slave));
    // SAFETY: only async-signal-safe system calls before exec, no allocations.
    unsafe {
        command.pre_exec(|| {
            if libc::setsid() < 0 || libc::ioctl(0, libc::TIOCSCTTY, 0) < 0 {
                return Err(io::Error::last_os_error());
            }
            Ok(())
        });
    }
    let writer = master.try_clone()?;
    let mut child = command.spawn()?;
    drop(command);
    thread::spawn(move || {
        for line in input.lines().map_while(Result::ok) {
            if writer
                .try_clone()
                .and_then(|fd| control(fd, &line))
                .is_err()
            {
                break;
            }
        }
    });
    let mut buf = [0u8; 16384];
    let mut connected = true;
    loop {
        let mut fd = libc::pollfd {
            fd: master.as_raw_fd(),
            events: libc::POLLIN,
            revents: 0,
        };
        // SAFETY: fd points to a single initialized entry and is valid for poll.
        let ready = unsafe { libc::poll(&mut fd, 1, 200) };
        if ready < 0 {
            let err = io::Error::last_os_error();
            if err.kind() == io::ErrorKind::Interrupted {
                continue;
            }
            return Err(err);
        }
        if ready == 0 {
            if child.try_wait()?.is_some() {
                break;
            }
            continue;
        }
        match master.read(&mut buf) {
            Ok(0) => break,
            Ok(n) => {
                if connected {
                    connected = output
                        .write_all(&buf[..n])
                        .and_then(|_| output.flush())
                        .is_ok();
                }
            }
            Err(e) if e.raw_os_error() == Some(libc::EIO) => break,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        }
    }
    let status = child.wait()?;
    Ok(status
        .code()
        .unwrap_or_else(|| 128 + status.signal().unwrap_or(1)))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn interactive_prompt_exit_and_tty() {
        let mut command = Command::new("/usr/bin/bash");
        command.args(["--noprofile","--norc","-c",r#"test -t 0 && test -t 1 && test -t 2 || exit 23; read -r -t 2 answer; printf 'reply=<%s>' "$answer"; exit 7"#]);
        let input = io::Cursor::new(b"{\"input\":\"yes\\n\"}\n");
        let mut output = vec![];
        assert_eq!(run(command, [82, 22], input, &mut output).unwrap(), 7);
        assert!(String::from_utf8(output).unwrap().contains("reply=<yes>"));
    }
}
